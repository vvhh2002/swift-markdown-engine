#if canImport(UIKit) && canImport(SwiftUI)
import SwiftUI
import UIKit
import MarkdownEngineCore

public struct NativeUITextViewWrapper: UIViewRepresentable {
    @Binding public var text: String
    public var configuration: MarkdownEditorConfiguration
    public var font: UIFont
    public var isEditable: Bool
    public var onLinkClick: ((String) -> Void)?

    public init(
        text: Binding<String>,
        configuration: MarkdownEditorConfiguration = .default,
        font: UIFont = .preferredFont(forTextStyle: .body),
        isEditable: Bool = true,
        onLinkClick: ((String) -> Void)? = nil
    ) {
        self._text = text
        self.configuration = configuration
        self.font = font
        self.isEditable = isEditable
        self.onLinkClick = onLinkClick
    }

    public func makeUIView(context: Context) -> NativeUITextView {
        let textView = NativeUITextView()
        textView.delegate = context.coordinator
        let checkboxTapRecognizer = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        checkboxTapRecognizer.cancelsTouchesInView = false
        textView.addGestureRecognizer(checkboxTapRecognizer)
        textView.backgroundColor = .clear
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.alwaysBounceVertical = true
        textView.textContainerInset = UIEdgeInsets(
            top: configuration.core.textInsets.vertical,
            left: configuration.core.textInsets.horizontal,
            bottom: configuration.core.textInsets.vertical,
            right: configuration.core.textInsets.horizontal
        )
        textView.markdownConfiguration = configuration
        textView.baseMarkdownFont = font
        let displayState = WikiLinkService.makeDisplayState(from: text)
        context.coordinator.wikiLinkMetadata = displayState.metadata
        context.coordinator.lastSyncedText = text
        textView.text = displayState.display
        textView.restyleMarkdown(wikiLinkIDProvider: context.coordinator.wikiLinkID(for:))
        return textView
    }

    public func updateUIView(_ uiView: NativeUITextView, context: Context) {
        uiView.markdownConfiguration = configuration
        uiView.baseMarkdownFont = font
        uiView.isEditable = isEditable
        context.coordinator.onLinkClick = onLinkClick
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
        uiView.restyleMarkdown(wikiLinkIDProvider: context.coordinator.wikiLinkID(for:))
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

        init(text: Binding<String>, onLinkClick: ((String) -> Void)?) {
            self._text = text
            self.onLinkClick = onLinkClick
        }

        func wikiLinkID(for range: NSRange) -> String? {
            wikiLinkMetadata[WikiLinkService.RangeKey(range)]?.id
        }

        public func textViewDidChange(_ textView: UITextView) {
            guard let nativeTextView = textView as? NativeUITextView else { return }
            guard !nativeTextView.isRestylingMarkdown else { return }
            syncStorageState(from: nativeTextView)
            restyle(nativeTextView)
        }

        public func textViewDidChangeSelection(_ textView: UITextView) {
            guard let nativeTextView = textView as? NativeUITextView else { return }
            guard !nativeTextView.isRestylingMarkdown else { return }
            restyle(nativeTextView)
        }

        public func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            guard let nativeTextView = textView as? NativeUITextView else { return true }
            if text == "\n",
               handleListContinuation(in: nativeTextView, range: range) {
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

        private func restyle(_ nativeTextView: NativeUITextView) {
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

        private func handleListContinuation(
            in textView: NativeUITextView,
            range: NSRange
        ) -> Bool {
            let nsText = (textView.text ?? "") as NSString
            guard range.location <= nsText.length else { return false }

            let currentLineRange = nsText.lineRange(for: NSRange(location: range.location, length: 0))
            let currentLine = nsText.substring(with: currentLineRange)
            let localCaret = max(0, range.location - currentLineRange.location)
            let beforeCaretRange = NSRange(location: 0, length: min(localCaret, (currentLine as NSString).length))
            let beforeCaret = (currentLine as NSString).substring(with: beforeCaretRange)
            let fullLineRange = NSRange(location: 0, length: (currentLine as NSString).length)

            guard let match = MarkdownListRules.listRegex.firstMatch(in: currentLine, range: fullLineRange) else {
                return false
            }

            let markerEnd = match.range(at: 1).location + match.range(at: 1).length
            let contentBeforeCaret = localCaret > markerEnd
                ? (currentLine as NSString).substring(with: NSRange(location: markerEnd, length: localCaret - markerEnd))
                : ""

            if contentBeforeCaret.trimmingCharacters(in: .whitespaces).isEmpty,
               beforeCaret.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count <= markerEnd {
                textView.textStorage.replaceCharacters(
                    in: NSRange(location: currentLineRange.location, length: localCaret),
                    with: ""
                )
                textView.selectedRange = NSRange(location: currentLineRange.location, length: 0)
                syncStorageState(from: textView)
                restyle(textView)
                return true
            }

            guard let prefix = MarkdownListRules.listContinuationPrefix(for: currentLine) else {
                return false
            }

            let insertion = "\n\(prefix)"
            textView.textStorage.replaceCharacters(in: range, with: insertion)
            textView.selectedRange = NSRange(
                location: range.location + insertion.utf16.count,
                length: 0
            )
            syncStorageState(from: textView)
            restyle(textView)
            return true
        }
    }
}
#endif
