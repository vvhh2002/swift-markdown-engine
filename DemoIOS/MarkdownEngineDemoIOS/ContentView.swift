import Foundation
import MarkdownEngine
import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var text: String = DemoMarkdownFixture.initialDocument
    @State private var isWikiLinkActive = false
    @State private var pendingInlineReplacement: InlineReplacementRequest?
    @State private var status = "Ready"
    @State private var caretCenteringDebug = "Caret reveal: pending"
    @State private var editorDebug = "Editor debug: pending"
    @State private var imageURLDebug = "Image URL: none"

    private let configuration = DemoMarkdownFixture.editorConfiguration
    private var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing")
    }
    private var isCaretCenteringUITest: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-caret-centering")
    }
    private var usesSidebarPalette: Bool {
        horizontalSizeClass == .regular
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            metadataBar
            Divider()
            if usesSidebarPalette {
                HStack(spacing: 0) {
                    tagPalette(axis: .vertical)
                        .frame(width: 250)
                    Divider()
                    editor
                }
            } else {
                tagPalette(axis: .horizontal)
                    .frame(height: 72)
                Divider()
                editor
            }
        }
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
                if ProcessInfo.processInfo.arguments.contains("--ui-testing-code-block-click") {
                    setDocument(DemoMarkdownFixture.codeBlockClickDocument, status: "Ready")
                } else if ProcessInfo.processInfo.arguments.contains("--ui-testing-caret-centering") {
                    setDocument(DemoMarkdownFixture.caretCenteringDocument, status: "Ready")
                } else {
                    resetDocument()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MarkdownEngineCaretCenteringDebug"))) { notification in
            guard isCaretCenteringUITest else { return }
            let reason = notification.userInfo?["reason"] as? String ?? "unknown"
            let policy = notification.userInfo?["policy"] as? String ?? "unknown"
            let delta = notification.userInfo?["delta"] as? Double ?? .nan
            let scrollY = notification.userInfo?["scrollY"] as? Double ?? .nan
            let value = String(
                format: "Caret reveal: reason=%@ policy=%@ delta=%.2f scrollY=%.2f",
                reason,
                policy,
                delta,
                scrollY
            )
            DispatchQueue.main.async {
                caretCenteringDebug = value
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MarkdownEngineEditorDebug"))) { notification in
            guard isUITesting else { return }
            let reason = notification.userInfo?["reason"] as? String ?? "unknown"
            let location = notification.userInfo?["selectionLocation"] as? Int ?? -1
            let length = notification.userInfo?["selectionLength"] as? Int ?? -1
            let textLength = notification.userInfo?["textLength"] as? Int ?? -1
            let isFirstResponder = notification.userInfo?["isFirstResponder"] as? Bool ?? false
            let containsFence = notification.userInfo?["containsFence"] as? Bool ?? false
            let value = "Editor debug: reason=\(reason) selection=\(location),\(length) length=\(textLength) firstResponder=\(isFirstResponder) containsFence=\(containsFence)"
            DispatchQueue.main.async {
                editorDebug = value
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: DemoImageProvider.didRequestImageURL)) { notification in
            let url = notification.userInfo?["url"] as? String ?? "unknown"
            DispatchQueue.main.async {
                imageURLDebug = "Image URL: \(url)"
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Text("MarkdownEngine Demo")
                .font(.headline)
                .accessibilityIdentifier("markdown-demo-title")

            Spacer()

            if isCaretCenteringUITest {
                Button("Input Probe") {
                    appendInputProbe()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("markdown-action-input-probe")
            }

            Button("Reset") {
                resetDocument()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("markdown-action-reset")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
    }

    private var metadataBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(status)
                    .accessibilityValue(status)
                    .accessibilityIdentifier("markdown-demo-status")

                Text(characterCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(characterCountText)
                    .accessibilityValue(characterCountText)
                    .accessibilityIdentifier("markdown-demo-character-count")
            }

            Text(imageURLDebug)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityLabel(imageURLDebug)
                .accessibilityValue(imageURLDebug)
                .accessibilityIdentifier("markdown-demo-image-url")

            if isCaretCenteringUITest {
                Text(caretCenteringDebug)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(caretCenteringDebug)
                    .accessibilityValue(caretCenteringDebug)
                    .accessibilityIdentifier("markdown-demo-caret-centering-debug")
            }

            if isUITesting {
                Text(editorDebug)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityLabel(editorDebug)
                    .accessibilityValue(editorDebug)
                    .accessibilityIdentifier("markdown-demo-editor-debug")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemBackground))
    }

    private var editor: some View {
        MarkdownEditor(
            text: $text,
            isWikiLinkActive: $isWikiLinkActive,
            pendingInlineReplacement: $pendingInlineReplacement,
            configuration: configuration,
            font: .preferredFont(forTextStyle: .body),
            documentId: "markdown-engine-demo-ios",
            onLinkClick: { target in
                DispatchQueue.main.async {
                    status = "Clicked wiki link: \(target)"
                }
            }
        )
        .background(Color(.systemBackground))
    }

    @ViewBuilder
    private func tagPalette(axis: Axis.Set) -> some View {
        ScrollView(axis, showsIndicators: true) {
            if axis == .vertical {
                VStack(alignment: .leading, spacing: 8) {
                    paletteContent
                }
                .padding(12)
            } else {
                HStack(spacing: 8) {
                    paletteContent
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
        .background(Color(.tertiarySystemBackground))
        .accessibilityIdentifier("markdown-demo-tag-palette")
    }

    private var paletteContent: some View {
        Group {
            Text("Tags")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("markdown-demo-tags-title")

            ForEach(DemoMarkdownTag.allCases) { tag in
                Button {
                    append(tag)
                } label: {
                    HStack(spacing: 6) {
                        Text(tag.badge)
                            .font(.system(.caption, design: tag.usesMonospacedBadge ? .monospaced : .default))
                            .frame(width: 34, alignment: .leading)
                        Text(tag.title)
                            .font(.caption)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 7)
                    .padding(.horizontal, 10)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(tag.title)
                .accessibilityIdentifier(tag.accessibilityIdentifier)
            }
        }
    }

    private func append(_ tag: DemoMarkdownTag) {
        appendDocument("\n\n\(tag.markdown)", status: "Inserted \(tag.title)")
    }

    private var characterCountText: String {
        "Characters: \((text as NSString).length)"
    }

    private func resetDocument() {
        setDocument(DemoMarkdownFixture.initialDocument, status: "Ready")
    }

    private func appendInputProbe() {
        appendDocument("\n\(DemoMarkdownFixture.inputProbeMarker)", status: "Inserted Input Probe")
    }

    private func setDocument(_ newText: String, status newStatus: String) {
        DispatchQueue.main.async {
            text = newText
            status = newStatus
        }
    }

    private func appendDocument(_ suffix: String, status newStatus: String) {
        DispatchQueue.main.async {
            text += suffix
            status = newStatus
        }
    }
}

private enum DemoMarkdownTag: String, CaseIterable, Identifiable {
    case heading1
    case heading2
    case bold
    case italic
    case strikethrough
    case link
    case wikiLink
    case inlineCode
    case codeBlock
    case blockquote
    case unorderedList
    case orderedList
    case taskList
    case table
    case image
    case horizontalRule
    case mermaid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .heading1: return "Heading 1"
        case .heading2: return "Heading 2"
        case .bold: return "Bold"
        case .italic: return "Italic"
        case .strikethrough: return "Strikethrough"
        case .link: return "Link"
        case .wikiLink: return "Wiki Link"
        case .inlineCode: return "Inline Code"
        case .codeBlock: return "Code Block"
        case .blockquote: return "Blockquote"
        case .unorderedList: return "Unordered List"
        case .orderedList: return "Ordered List"
        case .taskList: return "Task List"
        case .table: return "Table"
        case .image: return "Image"
        case .horizontalRule: return "Horizontal Rule"
        case .mermaid: return "Mermaid"
        }
    }

    var badge: String {
        switch self {
        case .heading1: return "H1"
        case .heading2: return "H2"
        case .bold: return "B"
        case .italic: return "I"
        case .strikethrough: return "S"
        case .link: return "[]()"
        case .wikiLink: return "[[]]"
        case .inlineCode: return "`x`"
        case .codeBlock: return "```"
        case .blockquote: return ">"
        case .unorderedList: return "*"
        case .orderedList: return "1."
        case .taskList: return "[ ]"
        case .table: return "| |"
        case .image: return "![ ]"
        case .horizontalRule: return "---"
        case .mermaid: return "mmd"
        }
    }

    var usesMonospacedBadge: Bool {
        switch self {
        case .link, .wikiLink, .inlineCode, .codeBlock, .blockquote, .orderedList, .taskList, .table, .image, .horizontalRule, .mermaid:
            true
        default:
            false
        }
    }

    var accessibilityIdentifier: String {
        "markdown-tag-\(rawValue)"
    }

    var markdown: String {
        switch self {
        case .heading1:
            return "# Inserted H1 Heading"
        case .heading2:
            return "## Inserted H2 Heading"
        case .bold:
            return "**Inserted bold text**"
        case .italic:
            return "*Inserted italic text*"
        case .strikethrough:
            return "~~Inserted strikethrough text~~"
        case .link:
            return "[Inserted link](https://example.com)"
        case .wikiLink:
            return "[[Inserted Wiki Page|demo-inserted-wiki]]"
        case .inlineCode:
            return "`insertedInlineCode()`"
        case .codeBlock:
            return """
            ```swift
            let inserted = true
            print(inserted)
            ```
            """
        case .blockquote:
            return "> Inserted blockquote"
        case .unorderedList:
            return """
            - Inserted unordered item
              - Nested unordered item
            """
        case .orderedList:
            return """
            3. Inserted ordered item
            1. Continues as the next number
            """
        case .taskList:
            return """
            - [ ] Inserted open task
            - [x] Inserted done task
            """
        case .table:
            return """
            | Left | Center | Right |
            | :--- | :----: | ----: |
            | data | Inserted table data | 42 |
            | engine | Inserted table engine | 108 |
            """
        case .image:
            return "![Inserted image](https://octodex.github.com/images/dojocat.jpg \"Inserted image\")"
        case .horizontalRule:
            return "---"
        case .mermaid:
            return """
            ```mermaid
            graph TD
              A[Inserted] --> B[Mermaid]
            ```
            """
        }
    }
}

private enum DemoMarkdownFixture {
    static let imageProvider = DemoImageProvider()

    static let editorConfiguration: MarkdownEditorConfiguration = {
        var configuration = MarkdownEditorConfiguration.default
        configuration.core.editingMode = .wysiwyg
        configuration.core.textInsets = TextInsets(horizontal: 20, vertical: 18)
        configuration.services.wikiLinks = DemoWikiLinkResolver()
        configuration.services.images = imageProvider
        return configuration
    }()

    static let initialDocument = """
    # MarkdownEngine

    A native iOS Markdown editor built on **UITextView**, bridged to SwiftUI.

    ## Inline Styles

    **Bold sample**

    *Italic sample*

    ~~Strikethrough sample~~

    [Link sample](https://example.com)

    [[Wiki sample|demo-wiki]]

    Inline `code` sample

    ## Blocks

    > Blockquote sample

    - Unordered item
      - Nested unordered item

    1. Ordered item
    1. Ordered continuation

    - [ ] Open task
    - [x] Done task

    ---

    ```swift
    let sample = "code block"
    print(sample)
    ```

    | Option | Description |
    | ------ | ----------- |
    | data | path to data files |
    | engine | template processor |

    ![Image sample](https://octodex.github.com/images/minion.png "Image sample")

    ```mermaid
    graph TD
      A[Demo] --> B[Rendered placeholder]
    ```
    """

    static let codeBlockClickDocument = """
    Before code block

    ```swift
    let sample = "code block"
    print(sample)
    ```

    After code block
    """

    static let caretCenteringDocument = (1...90)
        .map { String(format: "Caret centering fixture line %03d", $0) }
        .joined(separator: "\n")

    static let inputProbeMarker = "CENTERINGTYPETEST"
}

private struct DemoWikiLinkResolver: WikiLinkResolver {
    func resolve(displayName: String, range: NSRange) -> WikiLinkResolution? {
        let normalized = displayName
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
        return WikiLinkResolution(id: "demo-\(normalized)", exists: true)
    }
}

private final class DemoImageProvider: EmbeddedImageProvider, @unchecked Sendable {
    static let didRequestImageURL = Notification.Name("MarkdownEngineDemoIOSDidRequestImageURL")

    func image(for reference: EmbeddedImageRequest) -> UIImage? {
        requestImage(source: reference.name, label: reference.name)
    }

    func image(for reference: MarkdownImageRequest) -> UIImage? {
        requestImage(source: reference.source, label: reference.altText.isEmpty ? "Image" : reference.altText)
    }

    func fingerprint() -> AnyHashable {
        ObjectIdentifier(self)
    }

    private func requestImage(source: String, label: String) -> UIImage? {
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: Self.didRequestImageURL,
                object: self,
                userInfo: ["url": source]
            )
        }
        return Self.placeholderImage(label: label)
    }

    private static func placeholderImage(label: String) -> UIImage {
        let size = CGSize(width: 360, height: 170)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            UIColor.systemTeal.withAlphaComponent(0.95).setFill()
            context.fill(CGRect(origin: .zero, size: size))

            let insetRect = CGRect(x: 18, y: 18, width: size.width - 36, height: size.height - 36)
            UIColor.white.withAlphaComponent(0.16).setFill()
            UIBezierPath(roundedRect: insetRect, cornerRadius: 12).fill()

            let text = label.isEmpty ? "Markdown Image" : label
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 24),
                .foregroundColor: UIColor.white
            ]
            let measured = (text as NSString).size(withAttributes: attributes)
            let textRect = CGRect(
                x: max(20, (size.width - measured.width) / 2),
                y: (size.height - measured.height) / 2,
                width: min(size.width - 40, measured.width),
                height: measured.height
            )
            (text as NSString).draw(in: textRect, withAttributes: attributes)
        }
    }
}
