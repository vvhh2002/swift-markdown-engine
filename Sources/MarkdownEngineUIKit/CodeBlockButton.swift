//
//  CodeBlockButton.swift
//  MarkdownEngineUIKit
//
//  SwiftUI overlay button for fenced code blocks on iOS/iPadOS.
//

#if canImport(UIKit) && canImport(SwiftUI)
import SwiftUI
import UIKit

/// Drop-in SwiftUI overlay that renders a small copy button in the top-right
/// corner of a fenced code block.
public struct CodeBlockButton: View {
    /// The code block this button is attached to.
    public let selection: CodeBlockSelection
    /// Vertical inset from the code block's top edge.
    public let topInset: CGFloat
    /// Horizontal inset from the code block's trailing edge.
    public let trailingInset: CGFloat
    /// Closure invoked when the user taps the button.
    public let onCopy: () -> Void

    public init(
        selection: CodeBlockSelection,
        topInset: CGFloat = 6,
        trailingInset: CGFloat = 8,
        onCopy: @escaping () -> Void
    ) {
        self.selection = selection
        self.topInset = topInset
        self.trailingInset = trailingInset
        self.onCopy = onCopy
    }

    public var body: some View {
        Color.clear
            .frame(width: selection.rect.width, height: selection.rect.height)
            .overlay(alignment: .topTrailing) {
                Button(action: onCopy) {
                    HStack(spacing: 6) {
                        if let language = selection.language, !language.isEmpty {
                            Text(language.uppercased())
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.8))
                        }
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.8))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.3))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .padding(.top, topInset)
                .padding(.trailing, trailingInset)
            }
            .position(x: selection.rect.midX, y: selection.rect.midY)
    }
}
#endif
