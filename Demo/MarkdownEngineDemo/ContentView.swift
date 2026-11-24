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
    @State private var renderedElementDebugFrames: [RenderedElementDebugFrame] = []
    @State private var navigationSelectionDebug = "Selection: pending"
    @State private var pointerClickDebug = "Pointer click: pending"
    @State private var tableToolbarDebug = "Table toolbar: inactive"
    @State private var tableSelection: TableSelection?
    @State private var navigationTargetIndex = 0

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
    private var isNavigationUITest: Bool {
        ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("--ui-testing-navigation") }
    }
    private var navigationElementCaseIdentifier: String? {
        if let identifier = argumentValue(prefix: "--ui-testing-navigation-delete-case=") {
            return identifier
        }
        return argumentValue(prefix: "--ui-testing-navigation-left-case=")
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
            || isNavigationUITest
            || ProcessInfo.processInfo.arguments.contains("--ui-testing-code-block-click")
    }
    private var shouldShowRenderedElementDebugOverlay: Bool {
        isEditStateLifecycleUITest
            && argumentValue(prefix: "--ui-testing-sample-fixture=") != "table-overflow"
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
            let navigationContext = isNavigationUITest ? " navigationIndex=\(navigationTargetIndex)" : ""
            editStateLifecycleDebug = "Edit lifecycle: selection completed\(navigationContext) applied=\(applied) selection=\(location),\(length) length=\(textLength)"
        }
        .onReceive(NotificationCenter.default.publisher(for: DemoMarkdownFixture.editStateRevealRangeDidComplete)) { notification in
            guard isEditStateLifecycleUITest else { return }
            let applied = notification.userInfo?["applied"] as? Bool ?? false
            let location = notification.userInfo?["rangeLocation"] as? Int ?? -1
            let length = notification.userInfo?["rangeLength"] as? Int ?? -1
            let textLength = notification.userInfo?["textLength"] as? Int ?? -1
            let navigationContext = isNavigationUITest ? " navigationIndex=\(navigationTargetIndex)" : ""
            editStateLifecycleDebug = "Edit lifecycle: reveal completed\(navigationContext) applied=\(applied) range=\(location),\(length) length=\(textLength)"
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
            renderedElementDebugFrames = RenderedElementDebugFrame.parse(boxes)
            let visibleWidth = notification.userInfo?["visibleWidth"] as? Double ?? .nan
            let visibleHeight = notification.userInfo?["visibleHeight"] as? Double ?? .nan
            let scrollX = notification.userInfo?["scrollX"] as? Double ?? .nan
            let scrollY = notification.userInfo?["scrollY"] as? Double ?? .nan
            let visibleWindowX = notification.userInfo?["visibleWindowX"] as? Double ?? .nan
            let visibleWindowY = notification.userInfo?["visibleWindowY"] as? Double ?? .nan
            let visibleWindowWidth = notification.userInfo?["visibleWindowWidth"] as? Double ?? .nan
            let visibleWindowHeight = notification.userInfo?["visibleWindowHeight"] as? Double ?? .nan
            renderedElementBoxesDebug = String(
                format: "Render boxes: reason=%@ count=%d visible=0.0,0.0,%.1f,%.1f scroll=%.1f,%.1f visibleWindow=%.1f,%.1f,%.1f,%.1f\n%@",
                reason,
                count,
                visibleWidth,
                visibleHeight,
                scrollX,
                scrollY,
                visibleWindowX,
                visibleWindowY,
                visibleWindowWidth,
                visibleWindowHeight,
                boxes
            )
            let displayLocation = notification.userInfo?["displaySelectionLocation"] as? Int ?? -1
            let displayLength = notification.userInfo?["displaySelectionLength"] as? Int ?? -1
            let storageLocation = notification.userInfo?["storageSelectionLocation"] as? Int ?? -1
            let storageLength = notification.userInfo?["storageSelectionLength"] as? Int ?? -1
            let storageTextLength = notification.userInfo?["storageLength"] as? Int ?? -1
            let displayTextLength = notification.userInfo?["displayLength"] as? Int ?? -1
            let entryOrigin = notification.userInfo?["selectionEntryOrigin"] as? String ?? "unknown"
            let interactionState = notification.userInfo?["interactionState"] as? String ?? "unknown"
            let editState = notification.userInfo?["editState"] as? String ?? "unknown"
            let derivedDisplayState = notification.userInfo?["derivedDisplayState"] as? String ?? "unknown"
            let transitionReason = notification.userInfo?["transitionReason"] as? String ?? "unknown"
            let tableLayoutDebug = notification.userInfo?["tableLayoutDebug"] as? String ?? "tableDisplayMode=unknown"
            let publishedTableSelectionDebug = notification.userInfo?["publishedTableSelectionDebug"] as? String ?? "publishedTableSelection=unknown"
            let tableLayoutGeometry = notification.userInfo?["tableLayoutGeometry"] as? String ?? "tableGeometry=none"
            let tableToolbarActive = tableSelection == nil ? 0 : 1
            navigationSelectionDebug = "Selection: display=\(displayLocation),\(displayLength) storage=\(storageLocation),\(storageLength) origin=\(entryOrigin) interactionState=\(interactionState) editState=\(editState) derivedDisplayState=\(derivedDisplayState) transitionReason=\(transitionReason) \(tableLayoutDebug) \(publishedTableSelectionDebug) tableToolbarActive=\(tableToolbarActive) toolbarState=\(tableToolbarDebug) lengths=\(displayTextLength),\(storageTextLength)"
            renderedElementBoxesDebug += "\nState: origin=\(entryOrigin) interactionState=\(interactionState) editState=\(editState) derivedDisplayState=\(derivedDisplayState) transitionReason=\(transitionReason) \(tableLayoutDebug) \(publishedTableSelectionDebug) tableToolbarActive=\(tableToolbarActive) toolbarState=\(tableToolbarDebug)"
            renderedElementBoxesDebug += "\n\(tableLayoutGeometry)"
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MarkdownEngineAppKitPointerClickDebug"))) { notification in
            guard isEditStateLifecycleUITest else { return }
            pointerClickDebug = notification.userInfo?["debug"] as? String ?? "Pointer click: missing"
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
                        if let selection {
                            tableToolbarDebug = String(
                                format: "Table toolbar: active id=%d rect=%.1f,%.1f,%.1f,%.1f cell=%d,%d rows=%d columns=%d",
                                selection.id,
                                selection.rect.origin.x,
                                selection.rect.origin.y,
                                selection.rect.width,
                                selection.rect.height,
                                selection.context.selectedRowIndex,
                                selection.context.selectedColumnIndex,
                                selection.bodyRowCount,
                                selection.columnCount
                            )
                        } else {
                            tableToolbarDebug = "Table toolbar: inactive"
                        }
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
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("markdown-table-toolbar-host")
                    .accessibilityLabel("Table toolbar")
                    .accessibilityValue(tableToolbarDebug)
                    .zIndex(10)
                }

                Text(tableToolbarDebug)
                    .font(.caption2)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("markdown-table-toolbar-state")
                    .accessibilityLabel(tableToolbarDebug)
                    .accessibilityValue(tableToolbarDebug)
                    .zIndex(11)

                if shouldShowRenderedElementDebugOverlay {
                    RenderedElementDebugOverlay(frames: renderedElementDebugFrames)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(9)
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
                        if isNavigationUITest {
                            navigationTargetRevealButton
                            navigationTargetNextButton
                            navigationClearStateButton
                            navigationResetFixtureButton
                        } else if isDeletePreviousElementUITest {
                            deletePreviousTargetSelectionButton
                        } else if isDefaultElementEndClickUITest {
                            defaultElementEndClickClearStateButton
                            defaultElementEndClickRevealButton
                            defaultElementEndClickActivateButton
                        } else {
                            editStateTargetRevealButton
                            if editStateLifecycleCaseIdentifier == "table" {
                                tableTargetSelectionButton
                            }
                            if isEmptyLineInputUITest {
                                emptyLineTargetSelectionButton
                            } else {
                                markedTextTargetSelectionButton
                            }
                            markedTextButton
                            if isEmptyLineInputUITest {
                                committedMarkedTextButton
                            } else {
                                lifecycleInsertTextButton
                                lifecycleInsertElementButton
                                lifecycleInsertMoveButton
                                lifecycleInsertClickButton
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

                    if isNavigationUITest {
                        Text(navigationSelectionDebug)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(5)
                            .accessibilityLabel(navigationSelectionDebug)
                            .accessibilityValue(navigationSelectionDebug)
                            .accessibilityIdentifier("markdown-demo-selection-debug")

                        Text(pointerClickDebug)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(5)
                            .accessibilityLabel(pointerClickDebug)
                            .accessibilityValue(pointerClickDebug)
                            .accessibilityIdentifier("markdown-demo-pointer-click-debug")

                        Text(navigationStorageDebugText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(5)
                            .accessibilityLabel(navigationStorageDebugText)
                            .accessibilityValue(navigationStorageDebugText)
                            .accessibilityIdentifier("markdown-demo-navigation-debug")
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

    private var navigationTargetRevealButton: some View {
        Button("Nav Reveal") {
            requestNavigationTargetReveal()
        }
        .accessibilityIdentifier("markdown-action-navigation-reveal-target")
    }

    private var navigationTargetNextButton: some View {
        Button("Nav Next") {
            navigationTargetIndex += 1
            requestNavigationTargetReveal()
        }
        .accessibilityIdentifier("markdown-action-navigation-next-target")
    }

    private var navigationClearStateButton: some View {
        Button("Nav Clear") {
            requestNavigationClearState()
        }
        .accessibilityIdentifier("markdown-action-navigation-clear-state")
    }

    private var navigationResetFixtureButton: some View {
        Button("Nav Reset") {
            resetDocument()
        }
        .accessibilityIdentifier("markdown-action-navigation-reset-fixture")
    }

    private var editStateTargetRevealButton: some View {
        Button("Element Reveal") {
            requestEditStateTargetReveal()
        }
        .accessibilityIdentifier("markdown-action-lifecycle-reveal-target")
    }

    private var markedTextTargetSelectionButton: some View {
        Button("IME Target") {
            requestMarkedTextTargetSelection()
        }
        .accessibilityIdentifier("markdown-action-lifecycle-select-ime-target")
    }

    private var tableTargetSelectionButton: some View {
        Button("Table Select") {
            requestTableTargetSelection()
        }
        .accessibilityIdentifier("markdown-action-lifecycle-select-table")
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

    private var lifecycleInsertTextButton: some View {
        lifecycleInsertButton(
            title: "Insert Text",
            identifier: "markdown-action-lifecycle-insert-text",
            text: " LIFECYCLETEXT "
        )
    }

    private var lifecycleInsertElementButton: some View {
        lifecycleInsertButton(
            title: "Insert Element",
            identifier: "markdown-action-lifecycle-insert-element",
            text: " **LIFECYCLEELEMENT** "
        )
    }

    private var lifecycleInsertMoveButton: some View {
        lifecycleInsertButton(
            title: "Insert Move",
            identifier: "markdown-action-lifecycle-insert-move",
            text: "LIFECYCLEMOVE"
        )
    }

    private var lifecycleInsertClickButton: some View {
        lifecycleInsertButton(
            title: "Insert Click",
            identifier: "markdown-action-lifecycle-insert-click",
            text: "LIFECYCLECLICK"
        )
    }

    private func lifecycleInsertButton(title: String, identifier: String, text: String) -> some View {
        Button(title) {
            editStateLifecycleDebug = "Edit lifecycle: requested insert \(text)"
            NotificationCenter.default.post(
                name: DemoMarkdownFixture.editStateInsertTextRequest,
                object: nil,
                userInfo: ["text": text]
            )
        }
        .accessibilityIdentifier(identifier)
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

    private func requestTableTargetSelection() {
        let nsText = text as NSString
        let tableStart = nsText.range(of: "| Option | Value |")
        guard tableStart.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: table target unavailable"
            return
        }
        let remainingRange = NSRange(location: tableStart.location, length: nsText.length - tableStart.location)
        let dataRange = nsText.range(of: "data", options: [], range: remainingRange)
        let targetLocation = dataRange.location != NSNotFound
            ? dataRange.location
            : tableStart.location
        let target = NSRange(location: targetLocation, length: 0)
        editStateLifecycleDebug = "Edit lifecycle: requested Table selection=\(target.location),\(target.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateSetSelectionRequest,
            object: nil,
            userInfo: [
                "range": target,
                "coordinateSpace": "storage",
                "tableSelection": true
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

    private func requestNavigationTargetReveal() {
        guard let identifier = navigationElementCaseIdentifier else {
            editStateLifecycleDebug = "Edit lifecycle: navigation target unavailable"
            return
        }
        guard let targetRange = DemoMarkdownFixture.navigationTargetRange(
            in: text,
            for: identifier,
            occurrenceIndex: navigationTargetIndex
        ) else {
            editStateLifecycleDebug = "Edit lifecycle: navigation target missing index=\(navigationTargetIndex)"
            return
        }

        editStateLifecycleDebug = "Edit lifecycle: navigation reveal requested index=\(navigationTargetIndex) range=\(targetRange.location),\(targetRange.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateRevealRangeRequest,
            object: nil,
            userInfo: [
                "range": targetRange,
                "coordinateSpace": "storage"
            ]
        )
    }

    private func requestNavigationClearState() {
        let nsText = text as NSString
        let separatorRange = nsText.range(of: "\n\n")
        let location = separatorRange.location == NSNotFound
            ? 0
            : min(separatorRange.location + 1, nsText.length)
        let target = NSRange(location: location, length: 0)
        editStateLifecycleDebug = "Edit lifecycle: navigation clear requested selection=\(target.location),\(target.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateSetSelectionRequest,
            object: nil,
            userInfo: [
                "range": target,
                "coordinateSpace": "storage"
            ]
        )
    }

    private func requestEditStateTargetReveal() {
        guard let identifier = editStateLifecycleCaseIdentifier,
              let source = DemoMarkdownFixture.editStateSource(for: identifier) else {
            editStateLifecycleDebug = "Edit lifecycle: target unavailable"
            return
        }
        let nsText = text as NSString
        let range = nsText.range(of: source)
        guard range.location != NSNotFound else {
            editStateLifecycleDebug = "Edit lifecycle: target missing"
            return
        }

        editStateLifecycleDebug = "Edit lifecycle: reveal requested range=\(range.location),\(range.length)"
        NotificationCenter.default.post(
            name: DemoMarkdownFixture.editStateRevealRangeRequest,
            object: nil,
            userInfo: [
                "range": range,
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

    private var navigationStorageDebugText: String {
        "Navigation: text=\(escapedDebugText(text))"
    }

    private func escapedDebugText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    private func argumentValue(prefix: String) -> String? {
        ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix(prefix) }?
            .replacingOccurrences(of: prefix, with: "")
    }

    private func resetDocument() {
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"),
           let fixture = DemoMarkdownFixture.uiTestingFixture(for: ProcessInfo.processInfo.arguments) {
            text = fixture.document
            status = fixture.status
            tableSelection = nil
            tableToolbarDebug = "Table toolbar: inactive"
            return
        }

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
        tableToolbarDebug = "Table toolbar: inactive"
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
        case .horizontalRule: return "***"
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
            return "***"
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

private struct RenderedElementDebugFrame: Identifiable, Equatable {
    let id: String
    let kind: String
    let active: Bool
    let rect: CGRect

    static func parse(_ rawValue: String) -> [RenderedElementDebugFrame] {
        rawValue
            .split(separator: "\n", omittingEmptySubsequences: false)
            .compactMap { parseLine(String($0)) }
    }

    private static func parseLine(_ line: String) -> RenderedElementDebugFrame? {
        guard line.hasPrefix("kind=") else { return nil }
        let fields = Dictionary(
            uniqueKeysWithValues: line.split(separator: ";").compactMap { part -> (String, String)? in
                guard let equals = part.firstIndex(of: "=") else { return nil }
                return (
                    String(part[..<equals]),
                    String(part[part.index(after: equals)...])
                )
            }
        )
        guard let kind = fields["kind"],
              let boxValue = fields["box"],
              let rect = parseRect(boxValue) else {
            return nil
        }
        let active = fields["active"] == "1"
        let token = fields["token"] ?? "-"
        let displayRange = fields["displayRange"] ?? "-"
        let id = "\(kind):\(token):\(displayRange):\(rect.minX):\(rect.minY):\(rect.width):\(rect.height)"
        return RenderedElementDebugFrame(id: id, kind: kind, active: active, rect: rect)
    }

    private static func parseRect(_ value: String) -> CGRect? {
        let numbers = value.split(separator: ",").compactMap { Double($0) }
        guard numbers.count == 4,
              numbers.allSatisfy(\.isFinite),
              numbers[2] > 0,
              numbers[3] > 0 else {
            return nil
        }
        return CGRect(
            x: numbers[0],
            y: numbers[1],
            width: numbers[2],
            height: numbers[3]
        )
    }
}

private struct RenderedElementDebugOverlay: View {
    let frames: [RenderedElementDebugFrame]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(frames) { frame in
                Rectangle()
                    .fill(fillColor(for: frame))
                    .overlay(
                        Rectangle()
                            .stroke(strokeColor(for: frame), lineWidth: frame.active ? 2 : 1)
                    )
                    .frame(width: frame.rect.width, height: frame.rect.height)
                    .position(x: frame.rect.midX, y: frame.rect.midY)
            }
        }
    }

    private func strokeColor(for frame: RenderedElementDebugFrame) -> Color {
        frame.active ? .red : .cyan.opacity(0.75)
    }

    private func fillColor(for frame: RenderedElementDebugFrame) -> Color {
        frame.active ? .red.opacity(0.08) : .clear
    }
}

private enum DemoMarkdownFixture {
    static let editorConfiguration: MarkdownEditorConfiguration = {
        var configuration = MarkdownEditorConfiguration.default
        configuration.editingMode = .wysiwyg
        configuration.sourcePreviews = isNavigationUITest ? .disabled : .all
        configuration.textInsets = TextInsets(horizontal: 24, vertical: 22)
        configuration.textLayout = TextLayoutPolicy(showsLineNumbers: true, lineNumberGutterWidth: 52)
        configuration.scrollers = .alwaysVisible
        configuration.services.wikiLinks = DemoWikiLinkResolver()
        if isNavigationUITest {
            configuration.services.images = NoOpEmbeddedImageProvider()
            configuration.services.syntaxHighlighter = PlainTextSyntaxHighlighter()
        } else {
            configuration.services.images = URLLoadingEmbeddedImageProvider()
            configuration.services.syntaxHighlighter = HighlighterSwiftBridge(mode: .asynchronous)
        }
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

    private static var isNavigationUITest: Bool {
        ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("--ui-testing-navigation") }
    }

    private static let navigationElementIdentifiers = [
        "heading1",
        "heading2",
        "bold",
        "italic",
        "strikethrough",
        "link",
        "wikiLink",
        "inlineCode",
        "codeBlock",
        "blockquote",
        "unorderedList",
        "orderedList",
        "taskList",
        "table",
        "image",
        "horizontalRule",
        "mermaid"
    ]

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

    ***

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

    static func sampleRepresentativeDocument(for identifier: String) -> String? {
        switch identifier {
        case "markdown-test":
            return """
            # Sample Fixture: Markdown Test

            [toc]

            **Markdown** was created by [John Gruber](https://daringfireball.net/).

            ## Blocks

            > Quote from a representative Markdown sample.

            - [ ] Open task
            - [x] Done task

            ```swift
            let sample = "markdown"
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
            image-root-url: https://static.example.com/assets
            ---

            # Sample Fixture: Markdown Format CJK

            CJK probe: 标题与图片

            [TOC]

            ~~Deleted text~~ and **bold text**.

            ![Editor logo](/images/logos/editormd-logo-180x180.png)

            <img src="https://example.com/editor-md.png" style="zoom:50%" />
            """
        case "markdown-reference":
            return """
            # Sample Fixture: Markdown Reference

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
            # Sample Fixture: Table Editing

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
        case "table-overflow":
            return """
            # Sample Fixture: Table Overflow

            | Left | Center | Right |
            | :--- | :----: | ----: |
            | short | centered<br>test | $12 |
            | long | a very very very long centered value that must remain inside its cell and report overflow when the row height is locked | $1600 |
            """
        case "table-pasted-help":
            return """
            # inchNote Help

            inchNote is a focused Markdown editor for writing, organizing, and exporting notes.

            | First Header  | Second Header |
            | ------------- | ------------- |
            | Content Cell  | Content Cell  |
            | Content Cell  | Content Cell  |

            ## Start Writing

            - Use **bold**, *italic*, `inline code`, tables, task lists, math, diagrams, and images.
            - Switch between WYSIWYG and Source mode from the toolbar or View menu.
            - Open a folder to use Outline, File Tree, File List, quick open, and global search.

            ## Useful Shortcuts

            Keep writing after the pasted table.
            """
        case "draw-diagrams":
            return """
            # Sample Fixture: Draw Diagrams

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
            image-root-url: https://static.example.com/assets
            image-copy-destination: ./img
            ---

            # Sample Fixture: Use Images

            ![Local image](/blog/img/test.png "Local image")

            <img src="https://example.com/upload.gif" style="zoom:50%" />

            [Image setup](https://example.com/images/)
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

    ***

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
            return "***"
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
            return "***"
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
            return "***"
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

    static func navigationDeleteDocument(for identifier: String, otherIdentifier: String?) -> String? {
        navigationCombinationDocument(for: identifier, otherIdentifier: otherIdentifier, testElementFirst: false)
    }

    static func navigationLeftDocument(for identifier: String, otherIdentifier: String?) -> String? {
        navigationCombinationDocument(for: identifier, otherIdentifier: otherIdentifier, testElementFirst: true)
    }

    static func navigationArrowUpDocument() -> String {
        navigationElementIdentifiers
            .compactMap { editStateSource(for: $0) }
            .joined(separator: "\n\n")
    }

    static func navigationTargetRange(
        in document: String,
        for identifier: String,
        occurrenceIndex: Int
    ) -> NSRange? {
        guard occurrenceIndex >= 0 else {
            return nil
        }
        let nsDocument = document as NSString
        guard let source = editStateSource(for: identifier),
              let sourceStart = source
                .split(separator: "\n", omittingEmptySubsequences: false)
                .first
                .map(String.init) else {
            return nil
        }
        let marker = navigationTargetMarker(for: identifier, occurrenceIndex: occurrenceIndex)
        let markerRange = nsDocument.range(of: marker)
        if markerRange.location != NSNotFound {
            let searchLimit = NSRange(location: 0, length: markerRange.location)
            var searchRange = searchLimit
            var lastSourceRange: NSRange?
            while searchRange.length > 0 {
                let found = nsDocument.range(of: sourceStart, options: [], range: searchRange)
                guard found.location != NSNotFound else {
                    break
                }
                lastSourceRange = found
                let nextLocation = found.location + max(found.length, 1)
                searchRange = NSRange(
                    location: nextLocation,
                    length: max(0, markerRange.location - nextLocation)
                )
            }
            return lastSourceRange ?? markerRange
        }

        var searchRange = NSRange(location: 0, length: nsDocument.length)
        var remaining = occurrenceIndex
        while searchRange.length > 0 {
            let found = nsDocument.range(of: sourceStart, options: [], range: searchRange)
            guard found.location != NSNotFound else {
                return nil
            }
            if remaining == 0 {
                return found
            }
            remaining -= 1
            let nextLocation = found.location + max(found.length, 1)
            searchRange = NSRange(
                location: nextLocation,
                length: max(0, nsDocument.length - nextLocation)
            )
        }
        return nil
    }

    static func navigationTargetMarker(for identifier: String, occurrenceIndex: Int) -> String {
        "<!-- navigation-target:\(identifier):\(occurrenceIndex) -->"
    }

    private static func navigationCombinationDocument(
        for identifier: String,
        otherIdentifier: String?,
        testElementFirst: Bool
    ) -> String? {
        guard let testSource = editStateSource(for: identifier) else {
            return nil
        }
        let otherIdentifiers: [String]
        if let otherIdentifier, otherIdentifier != identifier {
            otherIdentifiers = [otherIdentifier]
        } else {
            otherIdentifiers = navigationElementIdentifiers.filter { $0 != identifier }
        }

        let sections = otherIdentifiers.enumerated().compactMap { index, otherIdentifier -> String? in
            guard let otherSource = editStateSource(for: otherIdentifier) else {
                return nil
            }
            let target = """
            \(testSource)
            \(navigationTargetMarker(for: identifier, occurrenceIndex: index))
            """
            if testElementFirst {
                return "\(target)\n\n\(otherSource)"
            }
            return "\(otherSource)\n\(target)"
        }
        guard !sections.isEmpty else {
            return nil
        }
        return sections.joined(separator: "\n\n")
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
        if let identifier = argumentValue(in: arguments, prefix: "--ui-testing-sample-fixture="),
           let document = sampleRepresentativeDocument(for: identifier) {
            return (document, "Sample Fixture \(identifier)")
        }
        if let identifier = argumentValue(in: arguments, prefix: "--ui-testing-navigation-delete-case="),
           let document = navigationDeleteDocument(
               for: identifier,
               otherIdentifier: argumentValue(in: arguments, prefix: "--ui-testing-navigation-other-case=")
           ) {
            return (document, "Navigation Delete Fixture \(identifier)")
        }
        if let identifier = argumentValue(in: arguments, prefix: "--ui-testing-navigation-left-case="),
           let document = navigationLeftDocument(
               for: identifier,
               otherIdentifier: argumentValue(in: arguments, prefix: "--ui-testing-navigation-other-case=")
           ) {
            return (document, "Navigation Left Fixture \(identifier)")
        }
        if arguments.contains("--ui-testing-navigation-up") {
            return (navigationArrowUpDocument(), "Navigation Up Fixture")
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
