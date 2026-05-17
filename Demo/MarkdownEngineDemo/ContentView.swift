//
//  ContentView.swift
//  MarkdownEngine
//
//  Created by Nicolas von Mallinckrodt on 29.04.26.
//

import SwiftUI
import MarkdownEngine

struct ContentView: View {
    @State private var text: String = DemoMarkdownFixture.initialDocument
    @State private var isWikiLinkActive = false
    @State private var pendingInlineReplacement: InlineReplacementRequest?
    @State private var status = "Ready"
    @State private var caretCenteringDebug = "Caret center: pending"

    private let configuration = DemoMarkdownFixture.editorConfiguration
    private var isCaretCenteringUITest: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-caret-centering")
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HStack(spacing: 0) {
                tagPalette
                Divider()
                MarkdownEditor(
                    text: $text,
                    isWikiLinkActive: $isWikiLinkActive,
                    pendingInlineReplacement: $pendingInlineReplacement,
                    configuration: configuration,
                    documentId: "markdown-engine-demo",
                    onLinkClick: { target in
                        status = "Clicked wiki link: \(target)"
                    }
                )
                .accessibilityIdentifier("markdown-demo-editor")
            }
        }
        .accessibilityIdentifier("markdown-demo-root")
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
                if ProcessInfo.processInfo.arguments.contains("--ui-testing-code-block-click") {
                    text = DemoMarkdownFixture.codeBlockClickDocument
                    status = "Ready"
                } else if ProcessInfo.processInfo.arguments.contains("--ui-testing-caret-centering") {
                    text = DemoMarkdownFixture.caretCenteringDocument
                    status = "Ready"
                } else {
                    resetDocument()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MarkdownEngineCaretCenteringDebug"))) { notification in
            guard isCaretCenteringUITest else { return }
            let reason = notification.userInfo?["reason"] as? String ?? "unknown"
            let delta = notification.userInfo?["delta"] as? Double ?? .nan
            let scrollY = notification.userInfo?["scrollY"] as? Double ?? .nan
            caretCenteringDebug = String(
                format: "Caret center: reason=%@ delta=%.2f scrollY=%.2f",
                reason,
                delta,
                scrollY
            )
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Text("MarkdownEngine Demo")
                .font(.headline)
                .accessibilityIdentifier("markdown-demo-title")

            Spacer()

            Button("Reset") {
                resetDocument()
            }
            .accessibilityIdentifier("markdown-action-reset")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var tagPalette: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Tags")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("markdown-demo-tags-title")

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

                if isCaretCenteringUITest {
                    Text(caretCenteringDebug)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(caretCenteringDebug)
                        .accessibilityValue(caretCenteringDebug)
                        .accessibilityIdentifier("markdown-demo-caret-centering-debug")
                }

                ForEach(DemoMarkdownTag.allCases) { tag in
                    Button {
                        append(tag)
                    } label: {
                        HStack(spacing: 8) {
                            Text(tag.badge)
                                .font(.system(.body, design: tag.usesMonospacedBadge ? .monospaced : .default))
                                .frame(width: 42, alignment: .leading)
                            Text(tag.title)
                                .font(.body)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 8)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(tag.title)
                    .accessibilityIdentifier(tag.accessibilityIdentifier)
                }
            }
            .padding(12)
        }
        .frame(width: 210)
        .background(.quaternary.opacity(0.28))
        .accessibilityIdentifier("markdown-demo-tag-palette")
    }

    private func append(_ tag: DemoMarkdownTag) {
        text += "\n\n\(tag.markdown)"
        status = "Inserted \(tag.title)"
    }

    private var characterCountText: String {
        "Characters: \((text as NSString).length)"
    }

    private func resetDocument() {
        text = DemoMarkdownFixture.initialDocument
        status = "Ready"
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
    static let editorConfiguration: MarkdownEditorConfiguration = {
        var configuration = MarkdownEditorConfiguration.default
        configuration.editingMode = .wysiwyg
        configuration.textInsets = TextInsets(horizontal: 24, vertical: 22)
        configuration.scrollers = .alwaysVisible
        configuration.services.wikiLinks = DemoWikiLinkResolver()
        configuration.services.images = URLLoadingEmbeddedImageProvider()
        return configuration
    }()

    static let initialDocument = """
    # MarkdownEngine

    A native macOS Markdown editor built on **TextKit 2**, bridged to SwiftUI.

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
}

private struct DemoWikiLinkResolver: WikiLinkResolver {
    func resolve(displayName: String, range: NSRange) -> WikiLinkResolution? {
        let normalized = displayName
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
        return WikiLinkResolution(id: "demo-\(normalized)", exists: true)
    }
}
