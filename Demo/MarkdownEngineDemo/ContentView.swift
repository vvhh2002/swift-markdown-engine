//
//  ContentView.swift
//  MarkdownEngine
//
//  Created by Nicolas von Mallinckrodt on 29.04.26.
//

import SwiftUI
import MarkdownEngine
import MarkdownEngineCodeBlocks

struct ContentView: View {
    @State private var text: String = DemoMarkdownFixture.startupDocument(for: ProcessInfo.processInfo.arguments)
    @State private var isWikiLinkActive = false
    @State private var pendingInlineReplacement: InlineReplacementRequest?
    @State private var status = "Ready"
    @State private var caretCenteringDebug = "Caret center: pending"
    @State private var editStateLifecycleDebug = "Edit lifecycle: pending"
    @State private var renderedElementBoxesDebug = "Render boxes: pending"
    @State private var tableSelection: TableSelection?

    private let configuration = DemoMarkdownFixture.editorConfiguration
    private var isCaretCenteringUITest: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-caret-centering")
    }
    private var isEmptyLineInputUITest: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-empty-line-input")
            || ProcessInfo.processInfo.arguments.contains("--ui-testing-empty-line-between-elements-input")
    }
    private var isSelectAllDeleteUITest: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-select-all-delete")
    }
    private var isDefaultElementEndClickUITest: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-default-element-end-click")
    }
    private var defaultElementEndClickCaseIdentifier: String? {
        ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix("--ui-testing-default-element-end-click-case=") }?
            .replacingOccurrences(of: "--ui-testing-default-element-end-click-case=", with: "")
    }
    private var editStateLifecycleCaseIdentifier: String? {
        ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix("--ui-testing-edit-state-case=") }?
            .replacingOccurrences(of: "--ui-testing-edit-state-case=", with: "")
            ?? deletePreviousElementCaseIdentifier
    }
    private var deletePreviousElementCaseIdentifier: String? {
        ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix("--ui-testing-delete-previous-case=") }?
            .replacingOccurrences(of: "--ui-testing-delete-previous-case=", with: "")
    }
    private var isEditStateLifecycleUITest: Bool {
        editStateLifecycleCaseIdentifier != nil
            || isEmptyLineInputUITest
            || isSelectAllDeleteUITest
            || isDefaultElementEndClickUITest
    }
    private var isDeletePreviousElementUITest: Bool {
        deletePreviousElementCaseIdentifier != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HStack(spacing: 0) {
                tagPalette
                Divider()
                editor
            }
        }
        .accessibilityIdentifier("markdown-demo-root")
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
                if let fixture = DemoMarkdownFixture.uiTestingFixture(for: ProcessInfo.processInfo.arguments) {
                    text = fixture.document
                    status = fixture.status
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
        .onReceive(NotificationCenter.default.publisher(for: DemoMarkdownFixture.editStateInsertTextDidComplete)) { notification in
            guard isEditStateLifecycleUITest else { return }
            let applied = notification.userInfo?["applied"] as? Bool ?? false
            let location = notification.userInfo?["selectionLocation"] as? Int ?? -1
            let length = notification.userInfo?["selectionLength"] as? Int ?? -1
            let textLength = notification.userInfo?["textLength"] as? Int ?? -1
            editStateLifecycleDebug = "Edit lifecycle: completed applied=\(applied) selection=\(location),\(length) length=\(textLength)"
        }
        .onReceive(NotificationCenter.default.publisher(for: DemoMarkdownFixture.editStateSetSelectionDidComplete)) { notification in
            guard isEditStateLifecycleUITest else { return }
            let applied = notification.userInfo?["applied"] as? Bool ?? false
            let location = notification.userInfo?["selectionLocation"] as? Int ?? -1
            let length = notification.userInfo?["selectionLength"] as? Int ?? -1
            let textLength = notification.userInfo?["textLength"] as? Int ?? -1
            editStateLifecycleDebug = "Edit lifecycle: selection completed applied=\(applied) selection=\(location),\(length) length=\(textLength)"
        }
        .onReceive(NotificationCenter.default.publisher(for: DemoMarkdownFixture.editStateRevealRangeDidComplete)) { notification in
            guard isDefaultElementEndClickUITest else { return }
            let applied = notification.userInfo?["applied"] as? Bool ?? false
            let location = notification.userInfo?["rangeLocation"] as? Int ?? -1
            let length = notification.userInfo?["rangeLength"] as? Int ?? -1
            let textLength = notification.userInfo?["textLength"] as? Int ?? -1
            editStateLifecycleDebug = "Edit lifecycle: reveal completed applied=\(applied) range=\(location),\(length) length=\(textLength)"
        }
        .onReceive(NotificationCenter.default.publisher(for: DemoMarkdownFixture.editStateMarkedTextDidComplete)) { notification in
            guard isEditStateLifecycleUITest else { return }
            let applied = notification.userInfo?["applied"] as? Bool ?? false
            let beforeLocation = notification.userInfo?["beforeSelectionLocation"] as? Int ?? -1
            let beforeLength = notification.userInfo?["beforeSelectionLength"] as? Int ?? -1
            let location = notification.userInfo?["selectionLocation"] as? Int ?? -1
            let length = notification.userInfo?["selectionLength"] as? Int ?? -1
            let markedLocation = notification.userInfo?["markedLocation"] as? Int ?? -1
            let markedLength = notification.userInfo?["markedLength"] as? Int ?? -1
            let hasMarkedText = notification.userInfo?["hasMarkedText"] as? Bool ?? false
            let committed = notification.userInfo?["committed"] as? Bool ?? false
            let textLength = notification.userInfo?["textLength"] as? Int ?? -1
            editStateLifecycleDebug = "Edit lifecycle: marked completed applied=\(applied) before=\(beforeLocation),\(beforeLength) selection=\(location),\(length) marked=\(markedLocation),\(markedLength) hasMarked=\(hasMarkedText) committed=\(committed) length=\(textLength)"
        }
        .onReceive(NotificationCenter.default.publisher(for: DemoMarkdownFixture.renderedElementBoxesDidChange)) { notification in
            guard isEditStateLifecycleUITest else { return }
            let reason = notification.userInfo?["reason"] as? String ?? "unknown"
            let count = notification.userInfo?["count"] as? Int ?? 0
            let boxes = notification.userInfo?["boxes"] as? String ?? ""
            renderedElementBoxesDebug = "Render boxes: reason=\(reason) count=\(count)\n\(boxes)"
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

    private var editor: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                MarkdownEditor(
                    text: $text,
                    isWikiLinkActive: $isWikiLinkActive,
                    pendingInlineReplacement: $pendingInlineReplacement,
                    configuration: configuration,
                    documentId: "markdown-engine-demo",
                    onLinkClick: { target in
                        status = "Clicked wiki link: \(target)"
                    },
                    onTableSelectionChange: { selection in
                        tableSelection = selection
                    }
                )
                .accessibilityIdentifier("markdown-demo-editor")

                if let tableSelection {
                    let toolbarWidth = max(144, geometry.size.width - 16)
                    MarkdownTableToolbar(
                        selection: tableSelection,
                        availableWidth: toolbarWidth,
                        onCommand: postTableEdit,
                        onResize: postTableResize
                    )
                    .offset(
                        x: tableToolbarX(for: tableSelection, editorWidth: geometry.size.width, toolbarWidth: toolbarWidth),
                        y: max(8, tableSelection.rect.minY - 40)
                    )
                    .zIndex(10)
                }
            }
        }
    }

    private func tableToolbarX(for selection: TableSelection, editorWidth: CGFloat, toolbarWidth: CGFloat) -> CGFloat {
        let proposedX = max(8, selection.rect.minX + 8)
        let maxX = max(8, editorWidth - toolbarWidth - 8)
        return min(proposedX, maxX)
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

                if isEditStateLifecycleUITest {
                    Text(editStateLifecycleDebug)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(editStateLifecycleDebug)
                        .accessibilityValue(editStateLifecycleDebug)
                        .accessibilityIdentifier("markdown-demo-edit-state-debug")

                    Text(renderedElementBoxesDebug)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .accessibilityLabel(renderedElementBoxesDebug)
                        .accessibilityValue(renderedElementBoxesDebug)
                        .accessibilityIdentifier("markdown-demo-render-box-debug")

                    VStack(alignment: .leading, spacing: 6) {
                        if isDeletePreviousElementUITest {
                            deletePreviousTargetSelectionButton
                        } else if isDefaultElementEndClickUITest {
                            defaultElementEndClickClearStateButton
                            defaultElementEndClickRevealButton
                            defaultElementEndClickActivateButton
                        } else {
                            if isEmptyLineInputUITest {
                                emptyLineTargetSelectionButton
                            } else {
                                markedTextTargetSelectionButton
                            }
                            markedTextButton
                            if isEmptyLineInputUITest {
                                committedMarkedTextButton
                            }
                            if editStateLifecycleCaseIdentifier == "blockquote" {
                                blockquoteEndSelectionButton
                            }
                        }
                    }

                    if isDeletePreviousElementUITest {
                        Text(deletePreviousStorageDebugText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(5)
                            .accessibilityLabel(deletePreviousStorageDebugText)
                            .accessibilityValue(deletePreviousStorageDebugText)
                            .accessibilityIdentifier("markdown-demo-delete-previous-debug")
                    }

                    if isEmptyLineInputUITest {
                        Text(emptyLineStorageDebugText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(5)
                            .accessibilityLabel(emptyLineStorageDebugText)
                            .accessibilityValue(emptyLineStorageDebugText)
                            .accessibilityIdentifier("markdown-demo-empty-line-debug")
                    }

                    if isSelectAllDeleteUITest {
                        Text(selectAllDeleteStorageDebugText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(5)
                            .accessibilityLabel(selectAllDeleteStorageDebugText)
                            .accessibilityValue(selectAllDeleteStorageDebugText)
                            .accessibilityIdentifier("markdown-demo-select-all-delete-debug")
                    }

                    if isDefaultElementEndClickUITest {
                        Text(defaultElementEndClickStorageDebugText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(5)
                            .accessibilityLabel(defaultElementEndClickStorageDebugText)
                            .accessibilityValue(defaultElementEndClickStorageDebugText)
                            .accessibilityIdentifier("markdown-demo-default-element-end-click-debug")
                    }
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

    private var blockquoteEndSelectionButton: some View {
        Button("Quote End") {
            requestBlockquoteEndSelection()
        }
        .accessibilityIdentifier("markdown-action-lifecycle-select-blockquote-end")
    }

    private var markedTextTargetSelectionButton: some View {
        Button("IME Target") {
            requestMarkedTextTargetSelection()
        }
        .accessibilityIdentifier("markdown-action-lifecycle-select-ime-target")
    }

    private var markedTextButton: some View {
        Button("IME") {
            editStateLifecycleDebug = "Edit lifecycle: requested marked text"
            NotificationCenter.default.post(
                name: DemoMarkdownFixture.editStateMarkedTextRequest,
                object: nil,
                userInfo: ["text": "拼"]
            )
        }
        .accessibilityIdentifier("markdown-action-lifecycle-simulate-ime")
    }

    private var committedMarkedTextButton: some View {
        Button("IME Commit") {
            editStateLifecycleDebug = "Edit lifecycle: requested marked text commit"
            NotificationCenter.default.post(
                name: DemoMarkdownFixture.editStateMarkedTextRequest,
                object: nil,
                userInfo: [
                    "text": "拼",
                    "commit": true
                ]
            )
        }
        .accessibilityIdentifier("markdown-action-lifecycle-simulate-ime-commit")
    }

    private var emptyLineTargetSelectionButton: some View {
        Button("Empty Line") {
            requestEmptyLineTargetSelection()
        }
        .accessibilityIdentifier("markdown-action-empty-line-select-target")
    }

    private var deletePreviousTargetSelectionButton: some View {
        Button("Delete Target") {
            requestDeletePreviousTargetSelection()
        }
        .accessibilityIdentifier("markdown-action-delete-previous-select-target")
    }

    private var defaultElementEndClickRevealButton: some View {
        Button("Reveal End Target") {
            requestDefaultElementEndClickReveal()
        }
        .accessibilityIdentifier("markdown-action-default-element-end-click-reveal-target")
    }

    private var defaultElementEndClickActivateButton: some View {
        Button("Activate End Target") {
            requestDefaultElementEndClickActiveSelection()
        }
        .accessibilityIdentifier("markdown-action-default-element-end-click-activate-target")
    }

    private var defaultElementEndClickClearStateButton: some View {
        Button("Clear End State") {
            requestDefaultElementEndClickClearState()
        }
        .accessibilityIdentifier("markdown-action-default-element-end-click-clear-state")
    }

    private func requestBlockquoteEndSelection() {
        let nsText = text as NSString
        let range = nsText.range(of: "> Lifecycle blockquote")
        guard range.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: selection unavailable"
            return
        }
        let target = NSRange(location: NSMaxRange(range), length: 0)
        editStateLifecycleDebug = "Edit lifecycle: requested Quote End selection=\(target.location),\(target.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateSetSelectionRequest,
            object: nil,
            userInfo: [
                "range": target,
                "coordinateSpace": "storage"
            ]
        )
    }

    private func requestMarkedTextTargetSelection() {
        guard let caseIdentifier = editStateLifecycleCaseIdentifier,
              let source = DemoMarkdownFixture.editStateSource(for: caseIdentifier),
              let targetProbe = DemoMarkdownFixture.editStateMarkedTextTargetProbe(for: caseIdentifier) else {
            editStateLifecycleDebug = "Edit lifecycle: IME target unavailable"
            return
        }
        let nsText = text as NSString
        let range = nsText.range(of: source)
        guard range.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: IME target source missing"
            return
        }
        let sourceNSString = source as NSString
        let probeRange = sourceNSString.range(of: targetProbe)
        guard probeRange.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: IME target probe missing"
            return
        }
        let targetOffset = probeRange.location + max(1, probeRange.length)
        let target = NSRange(location: range.location + min(targetOffset, sourceNSString.length), length: 0)
        editStateLifecycleDebug = "Edit lifecycle: requested IME Target selection=\(target.location),\(target.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateSetSelectionRequest,
            object: nil,
            userInfo: [
                "range": target,
                "coordinateSpace": "storage"
            ]
        )
    }

    private func requestEmptyLineTargetSelection() {
        let nsText = text as NSString
        let range = nsText.range(of: "\n\n")
        guard range.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: empty line missing"
            return
        }
        let target = NSRange(location: range.location + 1, length: 0)
        editStateLifecycleDebug = "Edit lifecycle: requested Empty Line selection=\(target.location),\(target.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateSetSelectionRequest,
            object: nil,
            userInfo: [
                "range": target,
                "coordinateSpace": "storage"
            ]
        )
    }

    private func requestDeletePreviousTargetSelection() {
        let nsText = text as NSString
        let range = nsText.range(of: DemoMarkdownFixture.deletePreviousTargetLine)
        guard range.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: delete target missing"
            return
        }
        let target = NSRange(location: range.location, length: 0)
        editStateLifecycleDebug = "Edit lifecycle: requested Delete Target selection=\(target.location),\(target.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateSetSelectionRequest,
            object: nil,
            userInfo: [
                "range": target,
                "coordinateSpace": "storage"
            ]
        )
    }

    private func requestDefaultElementEndClickReveal() {
        let identifier = defaultElementEndClickCaseIdentifier ?? "heading1"
        guard let source = DemoMarkdownFixture.defaultElementEndClickSource(for: identifier) else {
            editStateLifecycleDebug = "Edit lifecycle: default end target unavailable"
            return
        }
        let nsText = text as NSString
        let range = nsText.range(of: source)
        guard range.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: default end target missing"
            return
        }
        editStateLifecycleDebug = "Edit lifecycle: requested Default End Reveal range=\(range.location),\(range.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateRevealRangeRequest,
            object: nil,
            userInfo: [
                "range": range,
                "coordinateSpace": "storage"
            ]
        )
    }

    private func requestDefaultElementEndClickActiveSelection() {
        let identifier = defaultElementEndClickCaseIdentifier ?? "heading1"
        guard let source = DemoMarkdownFixture.defaultElementEndClickSource(for: identifier) else {
            editStateLifecycleDebug = "Edit lifecycle: default active target unavailable"
            return
        }
        let nsText = text as NSString
        let range = nsText.range(of: source)
        guard range.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: default active target missing"
            return
        }
        let targetOffset = min(max(1, range.length / 2), max(0, range.length - 1))
        let target = NSRange(location: range.location + targetOffset, length: 0)
        editStateLifecycleDebug = "Edit lifecycle: requested Default End Active selection=\(target.location),\(target.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateSetSelectionRequest,
            object: nil,
            userInfo: [
                "range": target,
                "coordinateSpace": "storage"
            ]
        )
    }

    private func requestDefaultElementEndClickClearState() {
        let nsText = text as NSString
        let range = nsText.range(of: "A native macOS")
        guard range.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: default clear target missing"
            return
        }
        let target = NSRange(location: range.location, length: 0)
        editStateLifecycleDebug = "Edit lifecycle: requested Default End Clear selection=\(target.location),\(target.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateSetSelectionRequest,
            object: nil,
            userInfo: [
                "range": target,
                "coordinateSpace": "storage"
            ]
        )
    }

    private var characterCountText: String {
        "Characters: \((text as NSString).length)"
    }

    private var deletePreviousStorageDebugText: String {
        "Delete previous: text=\(escapedDebugText(text))"
    }

    private var emptyLineStorageDebugText: String {
        "Empty line input: text=\(escapedDebugText(text))"
    }

    private var selectAllDeleteStorageDebugText: String {
        "Select all delete: text=\(escapedDebugText(text))"
    }

    private var defaultElementEndClickStorageDebugText: String {
        "Default element end click: text=\(escapedDebugText(text))"
    }

    private func escapedDebugText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    private func resetDocument() {
        if let caseIdentifier = deletePreviousElementCaseIdentifier,
           let fixture = DemoMarkdownFixture.deletePreviousElementDocument(for: caseIdentifier) {
            text = fixture
            status = "Delete Previous Fixture \(caseIdentifier)"
            return
        }

        if let caseIdentifier = editStateLifecycleCaseIdentifier,
           let fixture = DemoMarkdownFixture.editStateDocument(for: caseIdentifier) {
            text = fixture
            status = "Edit State Fixture \(caseIdentifier)"
            return
        }

        text = DemoMarkdownFixture.initialDocument
        status = "Ready"
        tableSelection = nil
    }

    private func postTableEdit(_ command: MarkdownTableEditCommand) {
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.tableEditRequest,
            object: nil,
            userInfo: [
                MarkdownTableEditCommand.notificationUserInfoKey: command.rawValue
            ]
        )
    }

    private func postTableResize(columnCount: Int, bodyRowCount: Int) {
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.tableEditRequest,
            object: nil,
            userInfo: [
                MarkdownTableEditCommand.notificationUserInfoKey: MarkdownTableEditCommand.resizeTable.rawValue,
                MarkdownTableEditingRules.columnCountUserInfoKey: columnCount,
                MarkdownTableEditingRules.bodyRowCountUserInfoKey: bodyRowCount
            ]
        )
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
        configuration.sourcePreviews = .all
        configuration.textInsets = TextInsets(horizontal: 24, vertical: 22)
        configuration.scrollers = .alwaysVisible
        configuration.services.wikiLinks = DemoWikiLinkResolver()
        configuration.services.images = URLLoadingEmbeddedImageProvider()
        configuration.services.syntaxHighlighter = HighlighterSwiftBridge(mode: .asynchronous)
        configuration.services.bus = MarkdownEditorBus(
            applyTableEditRequest: tableEditRequest,
            insertTextRequest: editStateInsertTextRequest,
            insertTextDidComplete: editStateInsertTextDidComplete,
            setSelectionRequest: editStateSetSelectionRequest,
            setSelectionDidComplete: editStateSetSelectionDidComplete,
            revealRangeRequest: editStateRevealRangeRequest,
            revealRangeDidComplete: editStateRevealRangeDidComplete,
            simulateMarkedTextRequest: editStateMarkedTextRequest,
            simulateMarkedTextDidComplete: editStateMarkedTextDidComplete,
            renderedElementBoxesDidChange: renderedElementBoxesDidChange
        )
        return configuration
    }()
    static let editStateInsertTextRequest = Notification.Name("MarkdownEngineDemoEditStateInsertText")
    static let editStateInsertTextDidComplete = Notification.Name("MarkdownEngineDemoEditStateInsertTextDidComplete")
    static let editStateSetSelectionRequest = Notification.Name("MarkdownEngineDemoEditStateSetSelection")
    static let editStateSetSelectionDidComplete = Notification.Name("MarkdownEngineDemoEditStateSetSelectionDidComplete")
    static let editStateRevealRangeRequest = Notification.Name("MarkdownEngineDemoEditStateRevealRange")
    static let editStateRevealRangeDidComplete = Notification.Name("MarkdownEngineDemoEditStateRevealRangeDidComplete")
    static let tableEditRequest = Notification.Name("MarkdownEngineDemoTableEdit")
    static let editStateMarkedTextRequest = Notification.Name("MarkdownEngineDemoEditStateMarkedText")
    static let editStateMarkedTextDidComplete = Notification.Name("MarkdownEngineDemoEditStateMarkedTextDidComplete")
    static let renderedElementBoxesDidChange = Notification.Name("MarkdownEngineDemoRenderedElementBoxesDidChange")
    static let deletePreviousTargetLine = "DELETE_BACKSPACE_TARGET"
    static let deletePreviousAfterLine = "After delete previous"
    static let emptyLineInputBeforeLine = "Before empty line input"
    static let emptyLineInputAfterLine = "After empty line input"
    static let defaultElementEndClickMarker = "DEFAULTENDCLICK"

    static func startupDocument(for arguments: [String]) -> String {
        if let fixture = uiTestingFixture(for: arguments) {
            return fixture.document
        }
        return initialDocument
    }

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

    `Standalone code`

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

    static func typoraRepresentativeDocument(for identifier: String) -> String? {
        switch identifier {
        case "markdown-test":
            return """
            # Typora Fixture: Markdown Test

            [toc]

            **Markdown** was created by [John Gruber](https://daringfireball.net/).

            ## Blocks

            > Quote from a representative Typora sample.

            - [ ] Open task
            - [x] Done task

            ```swift
            let sample = "typora"
            print(sample)
            ```

            $$
            a^2 + b^2 = c^2
            $$
            """
        case "markdown-format-cjk":
            return """
            ---
            title: YAML Front Matter
            typora-root-url: https://static.example.com/assets
            ---

            # Typora Fixture: Markdown Format CJK

            CJK probe: 标题与图片

            [TOC]

            ~~Deleted text~~ and **bold text**.

            ![Editor logo](/images/logos/editormd-logo-180x180.png)

            <img src="https://example.com/editor-md.png" style="zoom:50%" />
            """
        case "markdown-reference":
            return """
            # Typora Fixture: Markdown Reference

            See [Markdown syntax](https://daringfireball.net/projects/markdown/syntax).

            ## Table

            | Left | Right |
            | :--- | ----: |
            | alpha | 100 |

            ## Footnote

            Footnote probe[^note].

            [^note]: Representative footnote body.

            Inline `code` and ==highlight==.
            """
        case "table-editing":
            return """
            # Typora Fixture: Table Editing

            First Header | Second Header
            ------------ | -------------
            Content from cell 1 | Content from cell 2
            Content in the first column | Content in the second column

            | Default | Left  | Right | Center |
            | ------- | :---- | ----: | :----: |
            | cell1   | cell2 | cell3 | cell4  |

            | Style | Value |
            | --- | --- |
            | **Bold** | [Link](https://example.com) |
            """
        case "draw-diagrams":
            return """
            # Typora Fixture: Draw Diagrams

            ```sequence
            Alice->Bob: Hello Bob
            Bob-->Alice: Good thanks
            ```

            ```flow
            st=>start: Start
            op=>operation: Operation
            st->op
            ```

            ```mermaid
            graph LR
              A[Hard edge] --> B(Round edge)
            ```
            """
        case "use-images":
            return """
            ---
            typora-root-url: https://static.example.com/assets
            typora-copy-images-to: ./img
            ---

            # Typora Fixture: Use Images

            ![Local image](/blog/img/test.png "Local image")

            <img src="https://example.com/upload.gif" style="zoom:50%" />

            [Image setup](https://support.typora.io/Images/)
            """
        default:
            return nil
        }
    }

    static let codeBlockClickDocument = """
    Before code block

    ```swift
    let sample = "code block"
    print(sample)
    ```

    After code block
    """

    static let horizontalRuleClickDocument = """
    Before horizontal rule

    ---

    After horizontal rule
    """

    static let caretCenteringDocument = (1...90)
        .map { String(format: "Caret centering fixture line %03d", $0) }
        .joined(separator: "\n")

    static let emptyLineInputDocument = """
    \(emptyLineInputBeforeLine)

    \(emptyLineInputAfterLine)
    """

    static func emptyLineBetweenElementsInputDocument(beforeIdentifier: String, afterIdentifier: String) -> String? {
        guard let beforeSource = editStateSource(for: beforeIdentifier),
              let afterSource = editStateSource(for: afterIdentifier) else {
            return nil
        }
        return """
        \(beforeSource)

        \(afterSource)
        """
    }

    static func editStateSource(for identifier: String) -> String? {
        switch identifier {
        case "heading1":
            return "# Lifecycle H1 Heading"
        case "heading2":
            return "## Lifecycle H2 Heading"
        case "bold":
            return "**Lifecycle bold**"
        case "italic":
            return "*Lifecycle italic*"
        case "strikethrough":
            return "~~Lifecycle strikethrough~~"
        case "link":
            return "[Lifecycle link](https://example.com/lifecycle)"
        case "wikiLink":
            return "[[Lifecycle Wiki|lifecycle-wiki]]"
        case "inlineCode":
            return "Inline `lifecycleCode()` text"
        case "codeBlock":
            return """
            ```swift
            let lifecycle = "code block"
            print(lifecycle)
            ```
            """
        case "blockquote":
            return "> Lifecycle blockquote"
        case "unorderedList":
            return """
            + Lifecycle unordered
              * Lifecycle nested unordered
            """
        case "orderedList":
            return """
            7. Lifecycle ordered first
            1. Lifecycle ordered second
            """
        case "taskList":
            return "- [ ] Lifecycle task"
        case "table":
            return """
            | Option | Value |
            | :----- | ----: |
            | data | 42 |
            | engine | 108 |
            """
        case "image":
            return "![Lifecycle image](https://octodex.github.com/images/dojocat.jpg \"Lifecycle image\")"
        case "horizontalRule":
            return "---"
        case "mermaid":
            return """
            ```mermaid
            graph TD
              A[Lifecycle] --> B[Mermaid]
            ```
            """
        default:
            return nil
        }
    }

    static func defaultElementEndClickSource(for identifier: String) -> String? {
        switch identifier {
        case "heading1":
            return "# MarkdownEngine"
        case "heading2":
            return "## Inline Styles"
        case "bold":
            return "**Bold sample**"
        case "italic":
            return "*Italic sample*"
        case "strikethrough":
            return "~~Strikethrough sample~~"
        case "link":
            return "[Link sample](https://example.com)"
        case "wikiLink":
            return "[[Wiki sample|demo-wiki]]"
        case "inlineCode":
            return "`Standalone code`"
        case "blockquote":
            return "> Blockquote sample"
        case "unorderedList":
            return "  - Nested unordered item"
        case "orderedList":
            return "1. Ordered continuation"
        case "taskList":
            return "- [ ] Open task"
        case "horizontalRule":
            return "---"
        case "codeBlock":
            return """
            ```swift
            let sample = "code block"
            print(sample)
            ```
            """
        case "table":
            return """
            | Option | Description |
            | ------ | ----------- |
            | data | path to data files |
            | engine | template processor |
            """
        case "image":
            return "![Image sample](https://octodex.github.com/images/minion.png \"Image sample\")"
        case "mermaid":
            return """
            ```mermaid
            graph TD
              A[Demo] --> B[Rendered placeholder]
            ```
            """
        default:
            return nil
        }
    }

    static func editStateMarkedTextTargetProbe(for identifier: String) -> String? {
        switch identifier {
        case "inlineCode":
            return "lifecycleCode"
        case "codeBlock":
            return "let lifecycle"
        case "table":
            return "Option"
        case "horizontalRule":
            return "---"
        case "mermaid":
            return "Lifecycle"
        default:
            return "Lifecycle"
        }
    }

    static func editStateDocument(for identifier: String) -> String? {
        guard let source = editStateSource(for: identifier) else {
            return nil
        }

        return """
        Before edit lifecycle

        \(source)

        After edit lifecycle
        """
    }

    static func deletePreviousElementDocument(for identifier: String) -> String? {
        guard let source = editStateSource(for: identifier) else {
            return nil
        }

        return """
        Before delete previous

        \(source)
        \(deletePreviousTargetLine)

        \(deletePreviousAfterLine)
        """
    }

    static func uiTestingFixture(for arguments: [String]) -> (document: String, status: String)? {
        if arguments.contains("--ui-testing-code-block-click") {
            return (codeBlockClickDocument, "Ready")
        }
        if arguments.contains("--ui-testing-horizontal-rule-click") {
            return (horizontalRuleClickDocument, "Ready")
        }
        if arguments.contains("--ui-testing-caret-centering") {
            return (caretCenteringDocument, "Ready")
        }
        if arguments.contains("--ui-testing-empty-line-input") {
            return (emptyLineInputDocument, "Empty Line Input Fixture")
        }
        if let identifier = argumentValue(in: arguments, prefix: "--ui-testing-typora-fixture="),
           let document = typoraRepresentativeDocument(for: identifier) {
            return (document, "Typora Fixture \(identifier)")
        }
        if arguments.contains("--ui-testing-empty-line-between-elements-input") {
            let beforeIdentifier = argumentValue(
                in: arguments,
                prefix: "--ui-testing-empty-line-between-elements-before="
            ) ?? "heading1"
            let afterIdentifier = argumentValue(
                in: arguments,
                prefix: "--ui-testing-empty-line-between-elements-after="
            ) ?? "blockquote"
            if let document = emptyLineBetweenElementsInputDocument(
                beforeIdentifier: beforeIdentifier,
                afterIdentifier: afterIdentifier
            ) {
                return (document, "Empty Line Between Elements Input Fixture")
            }
        }
        if let identifier = argumentValue(in: arguments, prefix: "--ui-testing-delete-previous-case="),
           let document = deletePreviousElementDocument(for: identifier) {
            return (document, "Delete Previous Fixture \(identifier)")
        }
        if let identifier = argumentValue(in: arguments, prefix: "--ui-testing-edit-state-case="),
           let document = editStateDocument(for: identifier) {
            return (document, "Edit State Fixture \(identifier)")
        }
        return nil
    }

    private static func argumentValue(in arguments: [String], prefix: String) -> String? {
        arguments
            .first { $0.hasPrefix(prefix) }?
            .replacingOccurrences(of: prefix, with: "")
    }
}

private struct DemoWikiLinkResolver: WikiLinkResolver {
    func resolve(displayName: String, range: NSRange) -> WikiLinkResolution? {
        let normalized = displayName
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
        return WikiLinkResolution(id: "demo-\(normalized)", exists: true)
    }
}
