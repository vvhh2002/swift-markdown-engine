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
        private let onLinkClick: ((String) -> Void)?

        init(text: Binding<String>, onLinkClick: ((String) -> Void)?) {
            self._text = text
            self.onLinkClick = onLinkClick
        }

        func wikiLinkID(for range: NSRange) -> String? {
            wikiLinkMetadata[WikiLinkService.RangeKey(range)]?.id
        }

        public func textViewDidChange(_ textView: UITextView) {
            guard let nativeTextView = textView as? NativeUITextView else { return }
            let storageState = WikiLinkService.makeStorageState(
                from: nativeTextView.text ?? "",
                existingMetadata: wikiLinkMetadata,
                storedIdentifierProvider: { [weak nativeTextView] contentRange in
                    guard let textStorage = nativeTextView?.textStorage,
                          contentRange.length > 0 else { return nil }
                    return textStorage.attribute(.wikiLinkID, at: contentRange.location, effectiveRange: nil) as? String
                }
            )
            wikiLinkMetadata = storageState.metadata
            lastSyncedText = storageState.storage
            isApplyingText = true
            text = storageState.storage
            isApplyingText = false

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

        public func textView(
            _ textView: UITextView,
            shouldInteractWith URL: URL,
            in characterRange: NSRange,
            interaction: UITextItemInteraction
        ) -> Bool {
            if URL.scheme == nil,
               let target = wikiLinkID(for: characterRange) ?? URL.absoluteString.removingPercentEncoding {
                onLinkClick?(target)
                return false
            }
            return true
        }
    }
}
#endif
