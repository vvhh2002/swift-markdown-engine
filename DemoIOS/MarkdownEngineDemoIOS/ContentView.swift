import Foundation
import MarkdownEngine
import MarkdownEngineCodeBlocks
import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var text: String = DemoMarkdownFixture.initialDocument
    @State private var isWikiLinkActive = false
    @State private var pendingInlineReplacement: InlineReplacementRequest?
    @State private var status = "Ready"
    @State private var caretCenteringDebug = "Caret reveal: pending"
    @State private var caretCenteringDebugHistory: [String] = []
    @State private var editorDebug = "Editor debug: pending"
    @State private var keyboardDebug = "Keyboard debug: pending"
    @State private var imageURLDebug = "Image URL: none"
    @State private var imageURLDebugHistory: [String] = []
    @State private var editStateLifecycleDebug = "Edit lifecycle: pending"
    @State private var renderedElementBoxesDebug = "Render boxes: pending"
    @State private var tableSelection: TableSelection?
    @State private var documentGeneration = 0

    private let configuration = DemoMarkdownFixture.editorConfiguration
    private var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing")
    }
    private var isCaretCenteringUITest: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-caret-centering")
    }
    private var isKeyboardNavigationUITest: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-keyboard-navigation")
    }
    private var isKeyboardViewportUITest: Bool {
        ProcessInfo.processInfo.arguments.contains("--ui-testing-keyboard-viewport")
    }
    private var editStateLifecycleCaseIdentifier: String? {
        ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix("--ui-testing-edit-state-case=") }?
            .replacingOccurrences(of: "--ui-testing-edit-state-case=", with: "")
    }
    private var keyboardHoldRepeatCount: Int {
        intLaunchArgument(named: "--ui-testing-keyboard-hold-repeat", defaultValue: 8)
    }
    private var keyboardHoldInitialDelay: TimeInterval {
        timeIntervalLaunchArgument(named: "--ui-testing-keyboard-hold-initial-delay", defaultValue: 0.01)
    }
    private var keyboardHoldInterval: TimeInterval {
        timeIntervalLaunchArgument(named: "--ui-testing-keyboard-hold-interval", defaultValue: 0.01)
    }
    private var isEditStateLifecycleUITest: Bool {
        editStateLifecycleCaseIdentifier != nil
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
                if let fixture = DemoMarkdownFixture.uiTestingFixture(for: ProcessInfo.processInfo.arguments) {
                    setDocument(fixture.document, status: fixture.status)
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
                caretCenteringDebugHistory.append(value)
                caretCenteringDebugHistory = Array(caretCenteringDebugHistory.suffix(12))
                caretCenteringDebug = caretCenteringDebugHistory.joined(separator: " | ")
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
            let textKit2 = notification.userInfo?["textLayoutManagerAvailable"] as? Bool ?? false
            let layoutBridge = notification.userInfo?["layoutBridge"] as? String ?? "unknown"
            let bridgeDocumentLength = notification.userInfo?["layoutBridgeDocumentLength"] as? Int ?? -1
            let bridgeVisibleRange = notification.userInfo?["layoutBridgeVisibleRangeAvailable"] as? Bool ?? false
            let bridgeContentRect = notification.userInfo?["layoutBridgeContentRectAvailable"] as? Bool ?? false
            let bridgeHitTest = notification.userInfo?["layoutBridgeHitTestAvailable"] as? Bool ?? false
            let bridgeLineFragments = notification.userInfo?["layoutBridgeLineFragmentCount"] as? Int ?? -1
            let value = "Editor debug: reason=\(reason) selection=\(location),\(length) length=\(textLength) firstResponder=\(isFirstResponder) containsFence=\(containsFence) textKit2=\(textKit2) bridge=\(layoutBridge) bridgeDoc=\(bridgeDocumentLength) bridgeVisible=\(bridgeVisibleRange) bridgeContentRect=\(bridgeContentRect) bridgeHitTest=\(bridgeHitTest) bridgeLines=\(bridgeLineFragments)"
            DispatchQueue.main.async {
                editorDebug = value
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MarkdownEngineKeyboardDebug"))) { notification in
            guard isKeyboardNavigationUITest else { return }
            let source = notification.userInfo?["source"] as? String ?? "unknown"
            let key = notification.userInfo?["key"] as? String ?? "unknown"
            let handled = notification.userInfo?["handled"] as? Bool ?? false
            let repeatCount = notification.userInfo?["repeatCount"] as? Int ?? 0
            let location = notification.userInfo?["selectionLocation"] as? Int ?? -1
            let length = notification.userInfo?["selectionLength"] as? Int ?? -1
            let isFirstResponder = notification.userInfo?["isFirstResponder"] as? Bool ?? false
            let value = "Keyboard debug: source=\(source) key=\(key) handled=\(handled) repeatCount=\(repeatCount) selection=\(location),\(length) firstResponder=\(isFirstResponder)"
            DispatchQueue.main.async {
                keyboardDebug = value
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: DemoMarkdownFixture.simulateVerticalArrowHoldDidComplete)) { notification in
            guard isKeyboardNavigationUITest else { return }
            let applied = notification.userInfo?["applied"] as? Bool ?? false
            let key = notification.userInfo?["key"] as? String ?? "unknown"
            let repeatCount = notification.userInfo?["repeatCount"] as? Int ?? 0
            let location = notification.userInfo?["selectionLocation"] as? Int ?? -1
            let length = notification.userInfo?["selectionLength"] as? Int ?? -1
            let value = "Keyboard debug: source=holdComplete key=\(key) applied=\(applied) repeatCount=\(repeatCount) selection=\(location),\(length)"
            DispatchQueue.main.async {
                keyboardDebug = value
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: DemoMarkdownFixture.editStateInsertTextDidComplete)) { notification in
            guard isEditStateLifecycleUITest else { return }
            let applied = notification.userInfo?["applied"] as? Bool ?? false
            let location = notification.userInfo?["selectionLocation"] as? Int ?? -1
            let length = notification.userInfo?["selectionLength"] as? Int ?? -1
            let textLength = notification.userInfo?["textLength"] as? Int ?? -1
            let containsInsertedText = notification.userInfo?["containsInsertedText"] as? Bool ?? false
            let value = "Edit lifecycle: completed applied=\(applied) selection=\(location),\(length) length=\(textLength) containsInsertedText=\(containsInsertedText)"
            DispatchQueue.main.async {
                editStateLifecycleDebug = value
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: DemoMarkdownFixture.renderedElementBoxesDidChange)) { notification in
            guard isEditStateLifecycleUITest || isKeyboardViewportUITest else { return }
            let reason = notification.userInfo?["reason"] as? String ?? "unknown"
            let count = notification.userInfo?["count"] as? Int ?? 0
            let boxes = notification.userInfo?["boxes"] as? String ?? ""
            let value = "Render boxes: reason=\(reason) count=\(count)\n\(boxes)"
            DispatchQueue.main.async {
                renderedElementBoxesDebug = value
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: DemoImageProvider.didRequestImageURL)) { notification in
            let url = notification.userInfo?["url"] as? String ?? "unknown"
            DispatchQueue.main.async {
                appendImageURLDebug(url)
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

            if isKeyboardNavigationUITest {
                Button("Focus Done") {
                    focusDoneTaskEnd()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("markdown-action-focus-done-task")

                Button("Focus Image") {
                    focusDefaultImageEnd()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("markdown-action-focus-image")

                Button("Hold Up") {
                    simulateUpArrowHold()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("markdown-action-hold-up")

                Button("Hold Down") {
                    simulateDownArrowHold()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("markdown-action-hold-down")
            }

            if isKeyboardViewportUITest {
                Button("Focus Image") {
                    focusDefaultImageEnd()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("markdown-action-focus-image")

                Button("Show Keyboard") {
                    simulateKeyboardFrameChange()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("markdown-action-simulate-keyboard")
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
                .lineLimit(isUITesting ? nil : 1)
                .truncationMode(.middle)
                .accessibilityLabel(imageURLDebug)
                .accessibilityValue(imageURLDebug)
                .accessibilityIdentifier(isUITesting ? "markdown-demo-image-url-visible" : "markdown-demo-image-url")

            if isEditStateLifecycleUITest || isKeyboardViewportUITest {
                if isEditStateLifecycleUITest {
                    HStack(spacing: 8) {
                        lifecycleButton(title: "Text", identifier: "markdown-action-lifecycle-insert-text", text: " LIFECYCLETEXT ")
                        lifecycleButton(title: "Move", identifier: "markdown-action-lifecycle-insert-move", text: "LIFECYCLEMOVE")
                        lifecycleButton(title: "Click", identifier: "markdown-action-lifecycle-insert-click", text: "LIFECYCLECLICK")
                        lifecycleButton(title: "Element", identifier: "markdown-action-lifecycle-insert-element", text: " **LIFECYCLEELEMENT** ")
                        lifecycleSourceSelectionButton
                        lifecycleOutsideSelectionButton
                        if editStateLifecycleCaseIdentifier == "blockquote" {
                            blockquoteEndSelectionButton
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemBackground))
        .overlay(alignment: .topLeading) {
            uiTestDebugOverlay
        }
    }

    @ViewBuilder
    private var uiTestDebugOverlay: some View {
        if isUITesting {
            ZStack(alignment: .topLeading) {
                if isCaretCenteringUITest {
                    uiTestDebugText(
                        caretCenteringDebug,
                        identifier: "markdown-demo-caret-centering-debug"
                    )
                }

                uiTestDebugText(
                    imageURLDebug,
                    identifier: "markdown-demo-image-url"
                )

                uiTestDebugText(
                    editorDebug,
                    identifier: "markdown-demo-editor-debug"
                )

                if isKeyboardNavigationUITest {
                    uiTestDebugText(
                        keyboardDebug,
                        identifier: "markdown-demo-keyboard-debug"
                    )
                }

                if isEditStateLifecycleUITest || isKeyboardViewportUITest {
                    uiTestDebugText(
                        editStateLifecycleDebug,
                        identifier: "markdown-demo-edit-state-debug"
                    )
                    uiTestDebugText(
                        renderedElementBoxesDebug,
                        identifier: "markdown-demo-render-box-debug"
                    )
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func uiTestDebugText(_ value: String, identifier: String) -> some View {
        Text(value)
            .font(.caption2)
            .foregroundStyle(.clear)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(width: 1, height: 1, alignment: .topLeading)
            .clipped()
            .accessibilityLabel(value)
            .accessibilityValue(value)
            .accessibilityIdentifier(identifier)
    }

    private var editor: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                MarkdownEditor(
                    text: $text,
                    isWikiLinkActive: $isWikiLinkActive,
                    pendingInlineReplacement: $pendingInlineReplacement,
                    configuration: configuration,
                    font: .preferredFont(forTextStyle: .body),
                    documentId: "markdown-engine-demo-ios-\(documentGeneration)",
                    onLinkClick: { target in
                        DispatchQueue.main.async {
                            status = "Clicked wiki link: \(target)"
                        }
                    },
                    onTableSelectionChange: { selection in
                        tableSelection = selection
                    }
                )
                .background(Color(.systemBackground))

                if let tableSelection {
                    let editorAvailableWidth = max(144, geometry.size.width - 16)
                    let toolbarWidth = max(144, min(editorAvailableWidth, tableSelection.rect.width))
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
        appendDocument(
            "\n\n\(tag.markdown)",
            status: "Inserted \(tag.title)",
            observedImageURL: tag == .image ? "https://octodex.github.com/images/dojocat.jpg" : nil
        )
    }

    private func appendImageURLDebug(_ url: String) {
        imageURLDebugHistory.append(url)
        imageURLDebugHistory = Array(imageURLDebugHistory.suffix(8))
        imageURLDebug = "Image URL: \(imageURLDebugHistory.joined(separator: " | "))"
    }

    private func lifecycleButton(title: String, identifier: String, text: String) -> some View {
        Button(title) {
            editStateLifecycleDebug = "Edit lifecycle: requested \(title) text=\(text)"
            NotificationCenter.default.post(
                name: DemoMarkdownFixture.editStateInsertTextRequest,
                object: nil,
                userInfo: ["text": text]
            )
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier(identifier)
    }

    private var blockquoteEndSelectionButton: some View {
        Button("Quote") {
            requestBlockquoteEndSelection()
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("markdown-action-lifecycle-select-blockquote-end")
    }

    private var lifecycleSourceSelectionButton: some View {
        Button("Source") {
            requestLifecycleSourceSelection()
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("markdown-action-lifecycle-select-source")
    }

    private var lifecycleOutsideSelectionButton: some View {
        Button("Outside") {
            requestLifecycleOutsideSelection()
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("markdown-action-lifecycle-select-outside")
    }

    private func requestLifecycleSourceSelection() {
        guard let identifier = editStateLifecycleCaseIdentifier,
              let source = DemoMarkdownFixture.editStateSource(for: identifier) else {
            editStateLifecycleDebug = "Edit lifecycle: source selection unavailable"
            return
        }
        let nsText = text as NSString
        let sourceRange = nsText.range(of: source)
        guard sourceRange.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: source selection missing"
            return
        }
        let sourceLength = (source as NSString).length
        let offset = max(0, min(sourceLength - 1, sourceLength / 2))
        let target = NSRange(location: sourceRange.location + offset, length: 0)
        editStateLifecycleDebug = "Edit lifecycle: requested Source selection=\(target.location),\(target.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.setSelectionRequest,
            object: nil,
            userInfo: [
                "range": target,
                "coordinateSpace": "storage",
                "preserveStorageSelection": true
            ]
        )
    }

    private func requestLifecycleOutsideSelection() {
        let nsText = text as NSString
        let afterRange = nsText.range(of: "After edit lifecycle")
        let location = afterRange.location == NSNotFound ? nsText.length : NSMaxRange(afterRange)
        let target = NSRange(location: location, length: 0)
        editStateLifecycleDebug = "Edit lifecycle: requested Outside selection=\(target.location),\(target.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.setSelectionRequest,
            object: nil,
            userInfo: [
                "range": target,
                "coordinateSpace": "storage",
                "preserveStorageSelection": true
            ]
        )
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
            name: DemoMarkdownFixture.setSelectionRequest,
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

    private func resetDocument() {
        if let caseIdentifier = editStateLifecycleCaseIdentifier,
           let fixture = DemoMarkdownFixture.editStateDocument(for: caseIdentifier) {
            setDocument(fixture, status: "Edit State Fixture \(caseIdentifier)")
            return
        }

        setDocument(DemoMarkdownFixture.initialDocument, status: "Ready")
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

    private func appendInputProbe() {
        appendDocument("\n\(DemoMarkdownFixture.inputProbeMarker)", status: "Inserted Input Probe")
    }

    private func focusDoneTaskEnd() {
        let nsText = text as NSString
        let doneRange = nsText.range(of: "Done task")
        guard doneRange.location != NSNotFound else {
            status = "Done task missing"
            return
        }
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.setSelectionRequest,
            object: nil,
            userInfo: [
                "range": NSRange(location: NSMaxRange(doneRange), length: 0),
                "coordinateSpace": "storage"
            ]
        )
        status = "Focused Done task"
    }

    private func simulateDownArrowHold() {
        simulateArrowHold(key: "down", statusText: "Held Down arrow")
    }

    private func simulateUpArrowHold() {
        simulateArrowHold(key: "up", statusText: "Held Up arrow")
    }

    private func simulateArrowHold(key: String, statusText: String) {
        keyboardDebug = "Keyboard debug: source=holdRequested key=\(key) applied=false repeatCount=0 selection=-1,0"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.simulateVerticalArrowHoldRequest,
            object: nil,
            userInfo: [
                "key": key,
                "repeatCount": keyboardHoldRepeatCount,
                "initialDelay": keyboardHoldInitialDelay,
                "interval": keyboardHoldInterval
            ]
        )
        status = statusText
    }

    private func focusDefaultImageEnd() {
        let nsText = text as NSString
        let imageRange = nsText.range(of: "![Image sample]")
        guard imageRange.location != NSNotFound else {
            status = "Image not found"
            return
        }
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.setSelectionRequest,
            object: nil,
            userInfo: [
                "range": NSRange(location: NSMaxRange(imageRange), length: 0),
                "coordinateSpace": "storage"
            ]
        )
        status = "Focused Image"
    }

    private func simulateKeyboardFrameChange() {
        let screenBounds = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?
            .screen
            .bounds ?? UIScreen.main.bounds
        let keyboardTop = screenBounds.height * 0.25
        let keyboardFrame = CGRect(
            x: 0,
            y: keyboardTop,
            width: screenBounds.width,
            height: screenBounds.height - keyboardTop
        )
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.simulateKeyboardAvoidanceRequest,
            object: nil,
            userInfo: [
                "bottomInset": keyboardFrame.height
            ]
        )
        status = "Keyboard Frame Simulated"
    }

    private func intLaunchArgument(named name: String, defaultValue: Int) -> Int {
        let prefix = "\(name)="
        guard let value = ProcessInfo.processInfo.arguments
            .first(where: { $0.hasPrefix(prefix) })?
            .replacingOccurrences(of: prefix, with: ""),
              let parsed = Int(value) else {
            return defaultValue
        }
        return parsed
    }

    private func timeIntervalLaunchArgument(named name: String, defaultValue: TimeInterval) -> TimeInterval {
        let prefix = "\(name)="
        guard let value = ProcessInfo.processInfo.arguments
            .first(where: { $0.hasPrefix(prefix) })?
            .replacingOccurrences(of: prefix, with: ""),
              let parsed = Double(value) else {
            return defaultValue
        }
        return parsed
    }

    private func setDocument(_ newText: String, status newStatus: String) {
        DispatchQueue.main.async {
            documentGeneration += 1
            text = newText
            status = newStatus
            tableSelection = nil
            caretCenteringDebugHistory = []
            caretCenteringDebug = "Caret reveal: pending"
            imageURLDebugHistory = []
            imageURLDebug = "Image URL: none"
        }
    }

    private func appendDocument(
        _ suffix: String,
        status newStatus: String,
        observedImageURL: String? = nil
    ) {
        DispatchQueue.main.async {
            if let observedImageURL {
                appendImageURLDebug(observedImageURL)
            }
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
        configuration.core.sourcePreviews = .all
        configuration.core.textInsets = TextInsets(horizontal: 20, vertical: 18)
        configuration.services.wikiLinks = DemoWikiLinkResolver()
        configuration.services.images = imageProvider
        configuration.services.syntaxHighlighter = UIKitHighlighterSwiftBridge(mode: .asynchronous)
        configuration.services.bus = MarkdownEditorBus(
            applyTableEditRequest: tableEditRequest,
            insertTextRequest: editStateInsertTextRequest,
            insertTextDidComplete: editStateInsertTextDidComplete,
            setSelectionRequest: setSelectionRequest,
            setSelectionDidComplete: setSelectionDidComplete,
            simulateVerticalArrowHoldRequest: simulateVerticalArrowHoldRequest,
            simulateVerticalArrowHoldDidComplete: simulateVerticalArrowHoldDidComplete,
            simulateKeyboardAvoidanceRequest: simulateKeyboardAvoidanceRequest,
            renderedElementBoxesDidChange: shouldPublishRenderedElementBoxesDebug
                ? renderedElementBoxesDidChange
                : nil
        )
        return configuration
    }()

    static var shouldPublishRenderedElementBoxesDebug: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("--ui-testing-keyboard-viewport")
            || arguments.contains { $0.hasPrefix("--ui-testing-edit-state-case=") }
    }

    static let editStateInsertTextRequest = Notification.Name("MarkdownEngineDemoIOSEditStateInsertText")
    static let editStateInsertTextDidComplete = Notification.Name("MarkdownEngineDemoIOSEditStateInsertTextDidComplete")
    static let setSelectionRequest = Notification.Name("MarkdownEngineDemoIOSSetSelection")
    static let setSelectionDidComplete = Notification.Name("MarkdownEngineDemoIOSSetSelectionDidComplete")
    static let tableEditRequest = Notification.Name("MarkdownEngineDemoIOSTableEdit")
    static let simulateVerticalArrowHoldRequest = Notification.Name("MarkdownEngineDemoIOSSimulateVerticalArrowHold")
    static let simulateVerticalArrowHoldDidComplete = Notification.Name("MarkdownEngineDemoIOSSimulateVerticalArrowHoldDidComplete")
    static let simulateKeyboardAvoidanceRequest = Notification.Name("MarkdownEngineDemoIOSSimulateKeyboardAvoidance")
    static let renderedElementBoxesDidChange = Notification.Name("MarkdownEngineDemoIOSRenderedElementBoxesDidChange")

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

    static let caretCenteringDocument = (1...90)
        .map { String(format: "Caret centering fixture line %03d", $0) }
        .joined(separator: "\n")

    static let inputProbeMarker = "CENTERINGTYPETEST"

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

    static func uiTestingFixture(for arguments: [String]) -> (document: String, status: String)? {
        if arguments.contains("--ui-testing-code-block-click") {
            return (codeBlockClickDocument, "Ready")
        }
        if arguments.contains("--ui-testing-caret-centering") {
            return (caretCenteringDocument, "Ready")
        }
        if let identifier = argumentValue(in: arguments, prefix: "--ui-testing-typora-fixture="),
           let document = typoraRepresentativeDocument(for: identifier) {
            return (document, "Typora Fixture \(identifier)")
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
