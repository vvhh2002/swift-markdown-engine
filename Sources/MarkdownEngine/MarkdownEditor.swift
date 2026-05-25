#if canImport(SwiftUI)
import SwiftUI
import MarkdownEngineCore

#if canImport(AppKit)
import AppKit
import MarkdownEngineAppKit

public struct MarkdownEditor: View {
    @Binding private var text: String
    @Binding private var isWikiLinkActive: Bool
    @Binding private var pendingInlineReplacement: InlineReplacementRequest?

    public var configuration: MarkdownEditorConfiguration
    public var fontName: String
    public var fontSize: CGFloat
    public var documentId: String
    public var isEditable: Bool
    public var onPasteImage: ((NSPasteboard) -> String?)?
    public var onFileDrop: ((MarkdownEditorFileDropContext) -> String?)?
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

    public var body: some View {
        NativeTextViewWrapper(
            text: $text,
            isWikiLinkActive: $isWikiLinkActive,
            pendingInlineReplacement: $pendingInlineReplacement,
            configuration: configuration,
            fontName: fontName,
            fontSize: fontSize,
            documentId: documentId,
            isEditable: isEditable,
            onPasteImage: onPasteImage,
            onFileDrop: onFileDrop,
            onLinkClick: onLinkClick,
            onCaretRectChange: onCaretRectChange,
            onSelectionRangeChange: onSelectionRangeChange,
            onInlineSelectionChange: onInlineSelectionChange,
            onCodeBlockSelectionChange: onCodeBlockSelectionChange,
            onTableSelectionChange: onTableSelectionChange
        )
    }
}

#elseif canImport(UIKit)
import UIKit
import MarkdownEngineUIKit

public struct MarkdownEditor: View {
    @Binding private var text: String
    @Binding private var isWikiLinkActive: Bool
    @Binding private var pendingInlineReplacement: InlineReplacementRequest?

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

    public var body: some View {
        NativeUITextViewWrapper(
            text: $text,
            isWikiLinkActive: $isWikiLinkActive,
            pendingInlineReplacement: $pendingInlineReplacement,
            configuration: configuration,
            font: font,
            documentId: documentId,
            isEditable: isEditable,
            onPasteImage: onPasteImage,
            onLinkClick: onLinkClick,
            onCaretRectChange: onCaretRectChange,
            onSelectionRangeChange: onSelectionRangeChange,
            onInlineSelectionChange: onInlineSelectionChange,
            onCodeBlockSelectionChange: onCodeBlockSelectionChange,
            onTableSelectionChange: onTableSelectionChange
        )
    }
}
#endif
#endif
