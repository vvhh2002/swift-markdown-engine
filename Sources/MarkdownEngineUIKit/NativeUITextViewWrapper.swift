#if canImport(UIKit) && canImport(SwiftUI)
import SwiftUI
import UIKit
import MarkdownEngineCore

public struct NativeUITextViewWrapper: UIViewRepresentable {
    @Binding public var text: String
    public var configuration: MarkdownEditorConfiguration
    public var font: UIFont
    public var isEditable: Bool
    public var onPasteImage: ((UIPasteboard) -> String?)?
    public var onLinkClick: ((String) -> Void)?

    public init(
        text: Binding<String>,
        configuration: MarkdownEditorConfiguration = .default,
        font: UIFont = .preferredFont(forTextStyle: .body),
        isEditable: Bool = true,
        onPasteImage: ((UIPasteboard) -> String?)? = nil,
        onLinkClick: ((String) -> Void)? = nil
    ) {
        self._text = text
        self.configuration = configuration
        self.font = font
        self.isEditable = isEditable
        self.onPasteImage = onPasteImage
        self.onLinkClick = onLinkClick
    }

    public func makeUIView(context: Context) -> NativeUITextView {
        let textView = NativeUITextView()
        textView.delegate = context.coordinator
        textView.performMarkdownBacktab = { [weak textView, weak coordinator = context.coordinator] in
            guard let textView, let coordinator else { return }
            coordinator.handleBacktab(in: textView)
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
        let displayState = WikiLinkService.makeDisplayState(from: text)
        context.coordinator.wikiLinkMetadata = displayState.metadata
        context.coordinator.lastSyncedText = text
        textView.text = displayState.display
        context.coordinator.restyle(textView)
        return textView
    }

    public func updateUIView(_ uiView: NativeUITextView, context: Context) {
        uiView.markdownConfiguration = configuration
        uiView.baseMarkdownFont = font
        uiView.isEditable = isEditable
        uiView.onPasteImage = onPasteImage
        context.coordinator.onLinkClick = onLinkClick
        context.coordinator.configure(configuration: configuration, textView: uiView)
        uiView.textContainerInset = UIEdgeInsets(
            top: configuration.core.textInsets.vertical,
            left: configuration.core.textInsets.horizontal,
            bottom: configuration.core.textInsets.vertical,
            right: configuration.core.textInsets.horizontal
        )

        if !context.coordinator.isApplyingText,
           context.coordinator.lastSyncedText != text {
            let displayState = WikiLinkService.makeDisplayState(from: text)
            context.coordinator.wikiLinkMetadata = displayState.metadata
            context.coordinator.lastSyncedText = text
            uiView.text = displayState.display
        }
        context.coordinator.restyle(uiView)
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onLinkClick: onLinkClick)
    }

    public final class Coordinator: NSObject, UITextViewDelegate {
        @Binding private var text: String
        var wikiLinkMetadata: [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata] = [:]
        var lastSyncedText: String = ""
        var isApplyingText = false
        var onLinkClick: ((String) -> Void)?
        private var busObserverTokens: [NSObjectProtocol] = []
        private var findHighlightRanges: [NSRange] = []
        private var currentFindHighlightIndex: Int?

        init(text: Binding<String>, onLinkClick: ((String) -> Void)?) {
            self._text = text
            self.onLinkClick = onLinkClick
        }

        deinit {
            unsubscribeFromBusNotifications()
        }

        func configure(configuration: MarkdownEditorConfiguration, textView: NativeUITextView) {
            unsubscribeFromBusNotifications()
            let center = NotificationCenter.default
            let bus = configuration.services.bus

            if let name = bus.applyBoldRequest {
                let token = center.addObserver(
                    forName: name,
                    object: nil,
                    queue: .main
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.applyFormattingEdit(
                        MarkdownFormattingRules.toggleBold(
                            text: textView.text ?? "",
                            selectedRange: textView.selectedRange
                        ),
                        to: textView
                    )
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
                    self.applyFormattingEdit(
                        MarkdownFormattingRules.toggleItalic(
                            text: textView.text ?? "",
                            selectedRange: textView.selectedRange
                        ),
                        to: textView
                    )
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
                          let level = notification.userInfo?["level"] as? Int else { return }
                    self.applyFormattingEdit(
                        MarkdownFormattingRules.applyHeading(
                            level: level,
                            text: textView.text ?? "",
                            selectedRange: textView.selectedRange
                        ),
                        to: textView
                    )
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
        }

        func wikiLinkID(for range: NSRange) -> String? {
            wikiLinkMetadata[WikiLinkService.RangeKey(range)]?.id
        }

        public func textViewDidChange(_ textView: UITextView) {
            guard let nativeTextView = textView as? NativeUITextView else { return }
            guard !nativeTextView.isRestylingMarkdown else { return }
            syncStorageState(from: nativeTextView)
            restyle(nativeTextView)
            postSelectionStates(from: nativeTextView)
        }

        public func textViewDidChangeSelection(_ textView: UITextView) {
            guard let nativeTextView = textView as? NativeUITextView else { return }
            guard !nativeTextView.isRestylingMarkdown else { return }
            restyle(nativeTextView)
            postSelectionStates(from: nativeTextView)
        }

        public func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            guard let nativeTextView = textView as? NativeUITextView else { return true }
            if let edit = MarkdownTypingRules.edit(
                for: nativeTextView.text ?? "",
                affectedRange: range,
                replacement: text,
                configuration: nativeTextView.markdownConfiguration.core,
                horizontalRuleFillColumnCount: horizontalRuleFillColumnCount(for: nativeTextView)
            ) {
                apply(edit, to: nativeTextView)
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
                onLinkClick?(target)
                return false
            }
            return true
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  let textView = recognizer.view as? NativeUITextView else { return }

            var point = recognizer.location(in: textView)
            point.x -= textView.textContainerInset.left
            point.y -= textView.textContainerInset.top

            let glyphIndex = textView.layoutManager.glyphIndex(
                for: point,
                in: textView.textContainer
            )
            guard glyphIndex < textView.layoutManager.numberOfGlyphs else { return }
            let characterIndex = textView.layoutManager.characterIndexForGlyph(at: glyphIndex)
            guard characterIndex < textView.textStorage.length else { return }

            var effectiveRange = NSRange(location: 0, length: 0)
            guard let isChecked = textView.textStorage.attribute(
                .taskCheckbox,
                at: characterIndex,
                effectiveRange: &effectiveRange
            ) as? Bool else { return }

            let nsText = textView.textStorage.string as NSString
            let marker = nsText.substring(with: effectiveRange)
            guard marker.range(of: #"\[[ xX]\]"#, options: .regularExpression) != nil else { return }

            let replacement = isChecked ? "[ ]" : "[x]"
            textView.textStorage.replaceCharacters(in: effectiveRange, with: replacement)
            textView.selectedRange = NSRange(
                location: effectiveRange.location + replacement.utf16.count,
                length: 0
            )
            syncStorageState(from: textView)
            restyle(textView)
        }

        func restyle(_ nativeTextView: NativeUITextView) {
            let nsText = (nativeTextView.text ?? "") as NSString
            let tokens = MarkdownTokenizer.parseTokens(in: nativeTextView.text ?? "")
            let activeTokens = MarkdownDetection.computeActiveTokenIndices(
                selectionRange: nativeTextView.selectedRange,
                tokens: tokens,
                in: nsText
            )
            nativeTextView.restyleMarkdown(
                activeTokenIndices: activeTokens,
                wikiLinkIDProvider: wikiLinkID(for:)
            )
            applyFindHighlights(to: nativeTextView)
        }

        func handleBacktab(in textView: NativeUITextView) {
            guard let edit = MarkdownTypingRules.backtabEdit(
                for: textView.text ?? "",
                selectedRange: textView.selectedRange,
                configuration: textView.markdownConfiguration.core
            ) else { return }
            apply(edit, to: textView)
        }

        private func syncStorageState(from textView: NativeUITextView) {
            let storageState = WikiLinkService.makeStorageState(
                from: textView.text ?? "",
                existingMetadata: wikiLinkMetadata,
                storedIdentifierProvider: { [weak textView] contentRange in
                    guard let textStorage = textView?.textStorage,
                          contentRange.length > 0 else { return nil }
                    return textStorage.attribute(.wikiLinkID, at: contentRange.location, effectiveRange: nil) as? String
                }
            )
            wikiLinkMetadata = storageState.metadata
            lastSyncedText = storageState.storage
            isApplyingText = true
            text = storageState.storage
            isApplyingText = false
        }

        private func apply(_ edit: MarkdownTextEdit, to textView: NativeUITextView) {
            textView.textStorage.replaceCharacters(in: edit.range, with: edit.replacement)
            textView.selectedRange = edit.selectedRange
            syncStorageState(from: textView)
            restyle(textView)
            postSelectionStates(from: textView)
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
                textView.scrollRangeToVisible(range)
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

        private func applyFormattingEdit(_ edit: MarkdownTextEdit?, to textView: NativeUITextView) {
            guard let edit else { return }
            apply(edit, to: textView)
        }

        private func postSelectionStates(from textView: NativeUITextView) {
            let bus = textView.markdownConfiguration.services.bus
            let center = NotificationCenter.default
            let text = textView.text ?? ""
            let selection = textView.selectedRange

            if let name = bus.selectionBoldDidChange {
                center.post(
                    name: name,
                    object: nil,
                    userInfo: [
                        "isBold": MarkdownFormattingRules.isSelectionBold(text: text, selectedRange: selection)
                    ]
                )
            }
            if let name = bus.selectionItalicDidChange {
                center.post(
                    name: name,
                    object: nil,
                    userInfo: [
                        "isItalic": MarkdownFormattingRules.isSelectionItalic(text: text, selectedRange: selection)
                    ]
                )
            }
        }
    }
}
#endif
