import AppKit
import XCTest

struct MarkdownElementCase: Equatable {
    let identifier: String
    let title: String
    let kind: String
    let source: String
    let renderedProbe: String
    let sourceProbe: String

    static let all: [MarkdownElementCase] = [
        MarkdownElementCase(
            identifier: "heading1",
            title: "Heading 1",
            kind: "heading1",
            source: "# Lifecycle H1 Heading",
            renderedProbe: "Lifecycle H1 Heading",
            sourceProbe: "# Lifecycle H1 Heading"
        ),
        MarkdownElementCase(
            identifier: "heading2",
            title: "Heading 2",
            kind: "heading2",
            source: "## Lifecycle H2 Heading",
            renderedProbe: "Lifecycle H2 Heading",
            sourceProbe: "## Lifecycle H2 Heading"
        ),
        MarkdownElementCase(
            identifier: "bold",
            title: "Bold",
            kind: "bold",
            source: "**Lifecycle bold**",
            renderedProbe: "Lifecycle bold",
            sourceProbe: "**Lifecycle bold**"
        ),
        MarkdownElementCase(
            identifier: "italic",
            title: "Italic",
            kind: "italic",
            source: "*Lifecycle italic*",
            renderedProbe: "Lifecycle italic",
            sourceProbe: "*Lifecycle italic*"
        ),
        MarkdownElementCase(
            identifier: "strikethrough",
            title: "Strikethrough",
            kind: "strikethrough",
            source: "~~Lifecycle strikethrough~~",
            renderedProbe: "Lifecycle strikethrough",
            sourceProbe: "~~Lifecycle strikethrough~~"
        ),
        MarkdownElementCase(
            identifier: "link",
            title: "Link",
            kind: "link",
            source: "[Lifecycle link](https://example.com/lifecycle)",
            renderedProbe: "Lifecycle link",
            sourceProbe: "[Lifecycle link](https://example.com/lifecycle)"
        ),
        MarkdownElementCase(
            identifier: "wikiLink",
            title: "Wiki Link",
            kind: "wikiLink",
            source: "[[Lifecycle Wiki|lifecycle-wiki]]",
            renderedProbe: "Lifecycle Wiki",
            sourceProbe: "[[Lifecycle Wiki|lifecycle-wiki]]"
        ),
        MarkdownElementCase(
            identifier: "inlineCode",
            title: "Inline Code",
            kind: "inlineCode",
            source: "Inline `lifecycleCode()` text",
            renderedProbe: "lifecycleCode()",
            sourceProbe: "`lifecycleCode()`"
        ),
        MarkdownElementCase(
            identifier: "codeBlock",
            title: "Code Block",
            kind: "codeBlock",
            source: """
            ```swift
            let lifecycle = "code block"
            print(lifecycle)
            ```
            """,
            renderedProbe: "let lifecycle",
            sourceProbe: "```swift"
        ),
        MarkdownElementCase(
            identifier: "blockquote",
            title: "Blockquote",
            kind: "blockQuote",
            source: "> Lifecycle blockquote",
            renderedProbe: "Lifecycle blockquote",
            sourceProbe: "> Lifecycle blockquote"
        ),
        MarkdownElementCase(
            identifier: "unorderedList",
            title: "Unordered List",
            kind: "unorderedListItem",
            source: """
            + Lifecycle unordered
              * Lifecycle nested unordered
            """,
            renderedProbe: "Lifecycle unordered",
            sourceProbe: "+ Lifecycle unordered"
        ),
        MarkdownElementCase(
            identifier: "orderedList",
            title: "Ordered List",
            kind: "orderedListItem",
            source: """
            7. Lifecycle ordered first
            1. Lifecycle ordered second
            """,
            renderedProbe: "Lifecycle ordered first",
            sourceProbe: "7. Lifecycle ordered first"
        ),
        MarkdownElementCase(
            identifier: "taskList",
            title: "Task List",
            kind: "taskListItem",
            source: "- [ ] Lifecycle task",
            renderedProbe: "Lifecycle task",
            sourceProbe: "- [ ] Lifecycle task"
        ),
        MarkdownElementCase(
            identifier: "table",
            title: "Table",
            kind: "table",
            source: """
            | Option | Value |
            | :----- | ----: |
            | data | 42 |
            | engine | 108 |
            """,
            renderedProbe: "Option",
            sourceProbe: "| Option | Value |"
        ),
        MarkdownElementCase(
            identifier: "image",
            title: "Image",
            kind: "image",
            source: "![Lifecycle image](https://octodex.github.com/images/dojocat.jpg \"Lifecycle image\")",
            renderedProbe: "Lifecycle image",
            sourceProbe: "![Lifecycle image]"
        ),
        MarkdownElementCase(
            identifier: "horizontalRule",
            title: "Horizontal Rule",
            kind: "horizontalRule",
            source: "***",
            renderedProbe: "Before edit lifecycle",
            sourceProbe: "***"
        ),
        MarkdownElementCase(
            identifier: "mermaid",
            title: "Mermaid",
            kind: "mermaid",
            source: """
            ```mermaid
            graph TD
              A[Lifecycle] --> B[Mermaid]
            ```
            """,
            renderedProbe: "Lifecycle",
            sourceProbe: "```mermaid"
        )
    ]

    var isTable: Bool {
        identifier == "table"
    }

    var keepsRenderedOnPointerClick: Bool {
        switch identifier {
        case "codeBlock", "horizontalRule", "image", "mermaid":
            return true
        default:
            return false
        }
    }

    var activatesPreviousSourceModeOnDelete: Bool {
        switch identifier {
        case "table", "image", "codeBlock", "mermaid", "horizontalRule":
            return true
        default:
            return false
        }
    }

    var usesPlainTextLineStartForDelete: Bool {
        identifier == "inlineCode" || identifier == "taskList"
    }

    var deleteLineStartClickPosition: ClickPosition {
        identifier == "taskList" ? .lineStartMargin : .start
    }

    var sourceStartProbe: String {
        source
            .split(separator: "\n", omittingEmptySubsequences: false)
            .first
            .map(String.init) ?? sourceProbe
    }

    func navigationTargetMarker(occurrenceIndex: Int) -> String {
        "<!-- navigation-target:\(identifier):\(occurrenceIndex) -->"
    }
}

struct RenderElementBox {
    let kind: String
    let token: Int?
    let active: Bool
    let source: String
    let display: String
    let displayRange: NSRange
    let storageRange: NSRange
    let rect: CGRect
    let textRect: CGRect
    let windowRect: CGRect?
    let windowTextRect: CGRect?

    func matches(_ element: MarkdownElementCase) -> Bool {
        kind == element.kind
            && (
                source.contains(element.sourceProbe)
                    || source.contains(element.renderedProbe)
                    || display.contains(element.renderedProbe)
                    || display.contains(element.sourceProbe)
            )
    }

    var usableTextRect: CGRect {
        textRect.isUsable ? textRect : rect
    }

    var usableWindowTextRect: CGRect? {
        if let windowTextRect, windowTextRect.isUsable {
            return windowTextRect
        }
        return windowRect
    }

    var usesBlockRectForEndClick: Bool {
        switch kind {
        case "codeBlock", "horizontalRule", "image", "mermaid":
            return true
        default:
            return false
        }
    }
}

struct RenderBoxesSnapshot {
    let boxes: [RenderElementBox]
    let visibleRect: CGRect?
    let visibleWindowRect: CGRect?
    let scrollOffset: CGPoint
}

struct MarkdownSelectionDebug {
    let displayRange: NSRange
    let storageRange: NSRange
    let displayLength: Int
    let storageLength: Int
}

struct MarkdownWYSIWYGStateDebug {
    let interactionState: String
    let editState: String
    let derivedDisplayState: String
    let transitionReason: String
    let selectionEntryOrigin: String
    let tableLayoutID: String?
    let tableLayoutGroupCount: Int?
    let tableDisplayMode: String?
    let cellDisplayMode: String?
    let layoutRowCount: Int?
    let layoutCellCount: Int?
    let layoutColumnCount: Int?
    let softBreakCount: Int?
    let wrappedCellCount: Int?
    let overflowCellCount: Int?
    let imageScaleCount: Int?
    let cellLineFragmentCount: Int?
    let verticalAlignment: String?
    let rowHeightMode: String?

    var hasRenderedTableLayout: Bool {
        (tableLayoutID?.isEmpty == false)
            && tableLayoutID != "none"
            && (tableLayoutGroupCount ?? 1) > 0
            && (layoutRowCount ?? 0) > 0
            && (layoutCellCount ?? 0) > 0
            && (layoutColumnCount ?? 0) > 0
            && (cellLineFragmentCount ?? 0) > 0
    }
}

enum MarkdownTableExpectedState {
    case structuredControls
    case cellSourceMode
    case wholeTableSourceMode
}

final class MarkdownDemoUITestDriver {
    private let testCase: XCTestCase
    private var lastClickDebug = "Last measured click: none"
    private var clickSequence = 0
    private var recentClickDebugEntries: [String] = []

    init(testCase: XCTestCase) {
        self.testCase = testCase
    }

    func launch(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"] + arguments
        app.launch()
        app.activate()
        return app
    }

    func waitForReady(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let window = app.windows["MarkdownEngine Demo"].firstMatch
        XCTAssertTrue(waitForExistingElement(window, timeout: 8), "Demo window did not appear", file: file, line: line)
        let editor = editor(in: app)
        XCTAssertTrue(waitForExistingElement(editor, timeout: 4), "Editor text view did not appear", file: file, line: line)
        return editor
    }

    func editor(in app: XCUIApplication) -> XCUIElement {
        let identified = app.textViews["markdown-native-text-view"]
        if waitForExistingElement(identified, timeout: 1) {
            return identified
        }
        return app.textViews.firstMatch
    }

    @discardableResult
    func click(
        _ box: RenderElementBox,
        in app: XCUIApplication,
        editor: XCUIElement,
        position: ClickPosition
    ) -> Bool {
        clickSequence += 1
        let clickIndex = clickSequence
        let snapshot = renderBoxesSnapshot(in: app)
        let currentBox = snapshot.boxes.first { $0.hasSameIdentity(as: box) } ?? box
        let beforeSelection = selectionDebug(in: app)
        if currentBox.kind == "table",
           let localRect = safeClickableLocalRect(for: currentBox, in: snapshot, editor: editor, position: position) {
            let point = clickPoint(in: localRect, position: position)
            let beforeClickDebug = clickDebug(
                coordinateSpace: "editor-local",
                point: point,
                rect: localRect,
                visibleRect: snapshot.visibleRect,
                snapshot: snapshot,
                box: currentBox,
                app: app,
                editor: editor
            )
            clickPoint(point, in: editor)
            recordClickDebug(
                beforeClickDebug,
                clickIndex: clickIndex,
                beforeSelection: beforeSelection,
                targetBox: currentBox,
                app: app
            )
            return true
        }
        if let windowRect = safeClickableWindowRect(for: currentBox, in: snapshot, position: position) {
            let point = clickPoint(in: windowRect, position: position)
            let beforeClickDebug = clickDebug(
                coordinateSpace: "window",
                point: point,
                rect: windowRect,
                visibleRect: snapshot.visibleWindowRect,
                snapshot: snapshot,
                box: currentBox,
                app: app,
                editor: editor
            )
            clickWindowPoint(point, in: app)
            recordClickDebug(
                beforeClickDebug,
                clickIndex: clickIndex,
                beforeSelection: beforeSelection,
                targetBox: currentBox,
                app: app
            )
            return true
        }
        if let localRect = safeClickableLocalRect(for: currentBox, in: snapshot, editor: editor, position: position) {
            let point = clickPoint(in: localRect, position: position)
            let beforeClickDebug = clickDebug(
                coordinateSpace: "editor-local",
                point: point,
                rect: localRect,
                visibleRect: snapshot.visibleRect,
                snapshot: snapshot,
                box: currentBox,
                app: app,
                editor: editor
            )
            clickPoint(point, in: editor)
            recordClickDebug(
                beforeClickDebug,
                clickIndex: clickIndex,
                beforeSelection: beforeSelection,
                targetBox: currentBox,
                app: app
            )
            return true
        }
        lastClickDebug = "Last measured click: no safe rect for token=\(currentBox.token.map(String.init) ?? "-") display=\(currentBox.displayRange.location),\(currentBox.displayRange.length) storage=\(currentBox.storageRange.location),\(currentBox.storageRange.length) scroll=\(formatPoint(snapshot.scrollOffset)) visibleWindow=\(snapshot.visibleWindowRect.map(formatRect) ?? "nil") visible=\(snapshot.visibleRect.map(formatRect) ?? "nil") beforeSelection=\(beforeSelection)"
        appendClickDebugEntry("click#\(clickIndex) \(lastClickDebug)")
        return false
    }

    private func clickPoint(in rect: CGRect, position: ClickPosition) -> CGPoint {
        let x: CGFloat
        switch position {
        case .start, .lineStartMargin:
            x = min(rect.maxX - 1, rect.minX + 1)
        case .center:
            x = rect.midX
        case .end:
            let endInset = min(max(rect.width * 0.12, 8), 28)
            x = max(rect.minX + endInset, rect.maxX - endInset)
        }
        let y: CGFloat
        switch position {
        case .start, .lineStartMargin, .end:
            let upperLineInset = min(4, max(1, rect.height - 2))
            y = rect.minY + upperLineInset
        case .center:
            y = rect.midY
        }
        return CGPoint(x: x, y: y)
    }

    func clickAndAssertExpectedState(
        for element: MarkdownElementCase,
        box: RenderElementBox,
        in editor: XCUIElement,
        app: XCUIApplication,
        position: ClickPosition,
        allowsMutatedSource: Bool = false,
        tableExpectedState: MarkdownTableExpectedState = .structuredControls,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for attempt in 0..<3 {
            let currentEditor = self.editor(in: app)
            guard click(box, in: app, editor: currentEditor, position: position) else {
                RunLoop.current.run(until: Date().addingTimeInterval(0.12))
                continue
            }
            if element.isTable {
                requestRenderedTableSelection(in: app)
            }
            if waitForExpectedState(
                for: element,
                app: app,
                editor: currentEditor,
                targetBox: box,
                allowsMutatedSource: allowsMutatedSource,
                tableExpectedState: tableExpectedState,
                timeout: attempt == 0 ? 1.5 : 3
            ) {
                return
            }
        }

        XCTFail(
            "\(element.title) should enter source edit state at the requested target. \(lastClickDebug) Recent clicks: \(recentClickDebugEntries.joined(separator: " || ")) Pointer: \(pointerClickDebug(in: app)) Selection: \(selectionDebug(in: app)) Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
    }

    private func requestRenderedTableSelection(in app: XCUIApplication) {
        let button = app.buttons["markdown-action-lifecycle-select-table"].firstMatch
        guard button.exists || waitForExistingElement(button, timeout: 0.8) else {
            return
        }
        button.click()
        RunLoop.current.run(until: Date().addingTimeInterval(0.18))
    }

    private func clickDebug(
        coordinateSpace: String,
        point: CGPoint,
        rect: CGRect,
        visibleRect: CGRect?,
        snapshot: RenderBoxesSnapshot,
        box: RenderElementBox,
        app: XCUIApplication,
        editor: XCUIElement
    ) -> String {
        let window = app.windows["MarkdownEngine Demo"].firstMatch
        let windowFrame = window.exists ? formatRect(window.frame) : "missing"
        let editorFrame = editor.exists ? formatRect(editor.frame) : "missing"
        return "Last measured click: space=\(coordinateSpace) point=\(formatPoint(point)) rect=\(formatRect(rect)) visible=\(visibleRect.map(formatRect) ?? "nil") scroll=\(formatPoint(snapshot.scrollOffset)) windowFrame=\(windowFrame) editorFrame=\(editorFrame) token=\(box.token.map(String.init) ?? "-") kind=\(box.kind) display=\(box.displayRange.location),\(box.displayRange.length) storage=\(box.storageRange.location),\(box.storageRange.length) box=\(formatRect(box.rect)) textBox=\(formatRect(box.textRect)) windowBox=\(box.windowRect.map(formatRect) ?? "nil") windowTextBox=\(box.windowTextRect.map(formatRect) ?? "nil")"
    }

    private func recordClickDebug(
        _ beforeClickDebug: String,
        clickIndex: Int,
        beforeSelection: String,
        targetBox: RenderElementBox,
        app: XCUIApplication
    ) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))
        let afterSnapshot = renderBoxesSnapshot(in: app)
        let afterSelection = selectionDebug(in: app)
        let pointerDebug = pointerClickDebug(in: app)
        let targetAfter = afterSnapshot.boxes.first(where: { $0.hasSameIdentity(as: targetBox) }).map { box in
            "targetAfterBox=\(formatRect(box.rect)) targetAfterTextBox=\(formatRect(box.textRect)) targetAfterWindowBox=\(box.windowRect.map(formatRect) ?? "nil") targetAfterWindowTextBox=\(box.windowTextRect.map(formatRect) ?? "nil") targetAfterDisplay=\(box.displayRange.location),\(box.displayRange.length) targetAfterStorage=\(box.storageRange.location),\(box.storageRange.length)"
        } ?? "targetAfter=nil"
        let activeBox = afterSnapshot.boxes.first(where: { $0.active }).map { box in
            "activeKind=\(box.kind) activeToken=\(box.token.map(String.init) ?? "-") activeDisplay=\(box.displayRange.location),\(box.displayRange.length) activeStorage=\(box.storageRange.location),\(box.storageRange.length) activeBox=\(formatRect(box.rect))"
        } ?? "active=nil"
        lastClickDebug = "\(beforeClickDebug) beforeSelection=\(beforeSelection) afterSelection=\(afterSelection) afterScroll=\(formatPoint(afterSnapshot.scrollOffset)) \(targetAfter) \(activeBox) pointer=\(pointerDebug)"
        appendClickDebugEntry("click#\(clickIndex) \(lastClickDebug)")
    }

    private func appendClickDebugEntry(_ entry: String) {
        recentClickDebugEntries.append(entry)
        if recentClickDebugEntries.count > 12 {
            recentClickDebugEntries.removeFirst(recentClickDebugEntries.count - 12)
        }
        print("[MarkdownUITestClick] \(entry)")
    }

    func clickPoint(_ point: CGPoint, in editor: XCUIElement) {
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: point.x, dy: point.y))
            .click()
    }

    func clickWindowPoint(_ point: CGPoint, in app: XCUIApplication) {
        let window = app.windows["MarkdownEngine Demo"].firstMatch
        XCTAssertTrue(waitForExistingElement(window, timeout: 2), "Demo window did not exist for measured click")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: point.x, dy: point.y))
            .click()
    }

    func waitForElementBox(
        _ element: MarkdownElementCase,
        in app: XCUIApplication,
        timeout: TimeInterval = 4
    ) -> RenderElementBox? {
        waitForRenderBoxes(in: app, timeout: timeout).first { $0.matches(element) }
    }

    func waitForCenteredElementBox(
        _ element: MarkdownElementCase,
        in app: XCUIApplication,
        editor: XCUIElement,
        timeout: TimeInterval = 4
    ) -> RenderElementBox? {
        let targetMidY = editor.frame.height / 2
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let candidates = waitForRenderBoxes(in: app, timeout: min(1, timeout)).filter { $0.matches(element) }
            if let candidate = candidates.min(by: {
                abs($0.usableTextRect.midY - targetMidY) < abs($1.usableTextRect.midY - targetMidY)
            }) {
                return candidate
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return waitForRenderBoxes(in: app, timeout: 1)
            .filter { $0.matches(element) }
            .min(by: {
                abs($0.usableTextRect.midY - targetMidY) < abs($1.usableTextRect.midY - targetMidY)
            })
    }

    func waitForNavigationTargetElementBox(
        _ element: MarkdownElementCase,
        occurrenceIndex: Int,
        in app: XCUIApplication,
        editor: XCUIElement? = nil,
        position: ClickPosition = .start,
        timeout: TimeInterval = 4
    ) -> RenderElementBox? {
        let marker = element.navigationTargetMarker(occurrenceIndex: occurrenceIndex)
        let deadline = Date().addingTimeInterval(timeout)
        var pendingStableBox: RenderElementBox?
        var pendingStableScrollOffset: CGPoint?
        repeat {
            let snapshot = renderBoxesSnapshot(in: app)
            if let box = navigationTargetElementBox(element, marker: marker, boxes: snapshot.boxes),
               isSafeClickCandidate(box, in: snapshot, editor: editor, position: position) {
                if let pendingStableBox,
                   let pendingStableScrollOffset,
                   box.hasStableGeometry(comparedTo: pendingStableBox) {
                    if snapshot.scrollOffset.isNearlyEqual(to: pendingStableScrollOffset) {
                        return box
                    }
                }
                pendingStableBox = box
                pendingStableScrollOffset = snapshot.scrollOffset
            } else {
                pendingStableBox = nil
                pendingStableScrollOffset = nil
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        } while Date() < deadline
        let snapshot = waitForRenderBoxesSnapshot(in: app, timeout: 1)
        return navigationTargetElementBox(element, marker: marker, boxes: snapshot.boxes)
            .flatMap { isSafeClickCandidate($0, in: snapshot, editor: editor, position: position) ? $0 : nil }
    }

    func waitForActiveElementBox(
        _ element: MarkdownElementCase,
        in app: XCUIApplication,
        timeout: TimeInterval = 3
    ) -> RenderElementBox? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let box = renderBoxesSnapshot(in: app).boxes.first(where: { $0.matches(element) && $0.active }) {
                return box
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return renderBoxesSnapshot(in: app).boxes.first { $0.matches(element) && $0.active }
    }

    func waitForRenderBoxes(in app: XCUIApplication, timeout: TimeInterval) -> [RenderElementBox] {
        waitForRenderBoxesSnapshot(in: app, timeout: timeout).boxes
    }

    func waitForRenderBoxesSnapshot(in app: XCUIApplication, timeout: TimeInterval) -> RenderBoxesSnapshot {
        let element = app.descendants(matching: .any)["markdown-demo-render-box-debug"]
        guard waitForExistingElement(element, timeout: min(2, timeout)) else {
            return RenderBoxesSnapshot(boxes: [], visibleRect: nil, visibleWindowRect: nil, scrollOffset: .zero)
        }
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let snapshot = renderBoxesSnapshot(in: app)
            if !snapshot.boxes.isEmpty {
                return snapshot
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return renderBoxesSnapshot(in: app)
    }

    func renderBoxesDebug(in app: XCUIApplication) -> String {
        textValue(of: app.descendants(matching: .any)["markdown-demo-render-box-debug"])
    }

    func renderBoxesSnapshot(in app: XCUIApplication) -> RenderBoxesSnapshot {
        parseRenderBoxesSnapshot(from: renderBoxesDebug(in: app))
    }

    func navigationDebug(in app: XCUIApplication) -> String {
        textValue(of: app.descendants(matching: .any)["markdown-demo-navigation-debug"])
    }

    func selectionDebug(in app: XCUIApplication) -> String {
        textValue(of: app.descendants(matching: .any)["markdown-demo-selection-debug"])
    }

    func pointerClickDebug(in app: XCUIApplication) -> String {
        textValue(of: app.descendants(matching: .any)["markdown-demo-pointer-click-debug"])
    }

    func currentSelectionDebug(in app: XCUIApplication) -> MarkdownSelectionDebug? {
        parseSelectionDebug(selectionDebug(in: app))
    }

    func currentWYSIWYGStateDebug(in app: XCUIApplication) -> MarkdownWYSIWYGStateDebug? {
        parseWYSIWYGStateDebug(selectionDebug(in: app))
            ?? parseWYSIWYGStateDebug(renderBoxesDebug(in: app))
    }

    func waitForWYSIWYGStateDebug(
        in app: XCUIApplication,
        timeout: TimeInterval = 3,
        satisfying predicate: (MarkdownWYSIWYGStateDebug) -> Bool
    ) -> MarkdownWYSIWYGStateDebug? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let state = currentWYSIWYGStateDebug(in: app),
               predicate(state) {
                return state
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        let state = currentWYSIWYGStateDebug(in: app)
        guard let state, predicate(state) else {
            return nil
        }
        return state
    }

    func assertRenderedTableLockedOverflowDebug(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let state = waitForWYSIWYGStateDebug(in: app) { state in
            (state.tableDisplayMode == "renderedTable" || state.tableDisplayMode == "structuredEdit")
                && state.cellDisplayMode == "renderedCell"
                && state.hasRenderedTableLayout
                && (state.overflowCellCount ?? 0) > 0
                && state.rowHeightMode?.hasPrefix("locked(") == true
                && !state.editState.contains("wholeTableSourceEditing")
        }
        let renderDebug = renderBoxesDebug(in: app)
        XCTAssertNotNil(
            state,
            "Expected locked-height rendered table overflow. Selection: \(selectionDebug(in: app)) Render boxes: \(renderDebug)",
            file: file,
            line: line
        )
        XCTAssertTrue(
            renderDebug.contains("overflow=1"),
            "Expected cell geometry debug to expose the overflowing cell. Render boxes: \(renderDebug)",
            file: file,
            line: line
        )
    }

    func assertRenderedTableScreenshotHasVisibleContent(
        _ box: RenderElementBox,
        in editor: XCUIElement,
        app: XCUIApplication,
        keepPassingScreenshot: Bool = false,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let screenshot = editor.screenshot()
        let targetRect = box.usableTextRect.insetBy(dx: 2, dy: 2)
        guard let tableSummary = bestScreenshotVisualSummary(
            in: targetRect,
            screenshot: screenshot,
            elementSize: editor.frame.size
        ) else {
            attachScreenshot(screenshot, name: "Rendered table screenshot decode failure")
            XCTFail(
                "Could not decode rendered table screenshot. Box: \(box) Render boxes: \(renderBoxesDebug(in: app))",
                file: file,
                line: line
            )
            return
        }

        let visibleBounds = tableSummary.brightBounds ?? .zero
        let hasEnoughInk = tableSummary.estimatedBrightPixelCount > 700
            && tableSummary.brightRatio > 0.002
        let spansTableContent = visibleBounds.width > min(100, targetRect.width * 0.18)
            && visibleBounds.height > min(28, targetRect.height * 0.18)

        if !hasEnoughInk || !spansTableContent {
            attachScreenshot(screenshot, name: "Rendered table visual content failure")
        }
        XCTAssertTrue(
            hasEnoughInk,
            "Rendered table screenshot should contain visible cell text. Summary: \(tableSummary.debugDescription) Box: \(box) Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
        XCTAssertTrue(
            spansTableContent,
            "Rendered table screenshot content should span table rows/columns, not only a border or toolbar. Summary: \(tableSummary.debugDescription) Box: \(box) Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )

        let lineNumberGutterWidth: CGFloat = 70
        let forbiddenMinX = min(lineNumberGutterWidth, max(0, box.usableTextRect.minX - 4))
        let forbiddenWidth = max(0, box.usableTextRect.minX - 4 - forbiddenMinX)
        guard forbiddenWidth > 8 else { return }
        let gutterBand = CGRect(
            x: forbiddenMinX,
            y: max(0, box.usableTextRect.minY),
            width: forbiddenWidth,
            height: min(box.usableTextRect.height, targetRect.height)
        )
        guard let gutterSummary = screenshotVisualSummary(
            in: gutterBand,
            screenshot: screenshot,
            elementSize: editor.frame.size,
            yOrigin: tableSummary.yOrigin
        ) else {
            return
        }
        let gutterIsClear = gutterSummary.estimatedBrightPixelCount < 260
            && gutterSummary.brightRatio < max(0.018, tableSummary.brightRatio * 0.35)
        if !gutterIsClear {
            attachScreenshot(screenshot, name: "Rendered table gutter visual failure")
        }
        XCTAssertTrue(
            gutterIsClear,
            "Rendered table screenshot should not draw cell content inside the line-number gutter. Gutter: \(gutterSummary.debugDescription) Table: \(tableSummary.debugDescription) Box: \(box) Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
        if keepPassingScreenshot {
            attachScreenshot(screenshot, name: "Rendered table visual content pass")
            let attachment = XCTAttachment(
                string: "Table: \(tableSummary.debugDescription)\nGutter: \(gutterSummary.debugDescription)\nBox: \(box)\nRender boxes: \(renderBoxesDebug(in: app))"
            )
            attachment.name = "Rendered table screenshot pixel summary"
            attachment.lifetime = .keepAlways
            testCase.add(attachment)
        }
    }

    func assertRenderBoxClearsLineNumberGutter(
        _ box: RenderElementBox,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let minimumTextStartX: CGFloat = 70
        XCTAssertGreaterThanOrEqual(
            box.usableTextRect.minX,
            minimumTextStartX,
            "Rendered text should start after the line-number gutter. Box: \(box) Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
    }

    func waitForCollapsedSelection(
        in app: XCUIApplication,
        targetBox: RenderElementBox,
        timeout: TimeInterval = 2
    ) -> MarkdownSelectionDebug? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let selection = currentSelectionDebug(in: app),
               selection.storageRange.length == 0,
               selection.displayRange.length == 0,
               (
                   targetBox.storageRange.containsLocation(selection.storageRange.location)
                       || targetBox.displayRange.containsLocation(selection.displayRange.location)
               ) {
                return selection
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        let selection = currentSelectionDebug(in: app)
        guard let selection,
              selection.storageRange.length == 0,
              selection.displayRange.length == 0,
              (
                  targetBox.storageRange.containsLocation(selection.storageRange.location)
                      || targetBox.displayRange.containsLocation(selection.displayRange.location)
              ) else {
            return nil
        }
        return selection
    }

    func waitForCollapsedLineStartSelection(
        before targetBox: RenderElementBox,
        in app: XCUIApplication,
        timeout: TimeInterval = 2
    ) -> MarkdownSelectionDebug? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let selection = currentSelectionDebug(in: app),
               selection.isCollapsedLineStart(before: targetBox) {
                return selection
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        let selection = currentSelectionDebug(in: app)
        guard let selection,
              selection.isCollapsedLineStart(before: targetBox) else {
            return nil
        }
        return selection
    }

    func editStateDebug(in app: XCUIApplication) -> String {
        textValue(of: app.descendants(matching: .any)["markdown-demo-edit-state-debug"])
    }

    func editorValue(_ editor: XCUIElement) -> String {
        textValue(of: editor)
    }

    func waitForEditorValue(containing expected: String, in editor: XCUIElement, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if editorValue(editor).contains(expected) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return editorValue(editor).contains(expected)
    }

    func waitForNavigationDebug(containing expected: String, in app: XCUIApplication, timeout: TimeInterval = 3) -> Bool {
        let element = app.descendants(matching: .any)["markdown-demo-navigation-debug"]
        guard waitForExistingElement(element, timeout: min(2, timeout)) else {
            return false
        }
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if navigationDebug(in: app).contains(expected) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return navigationDebug(in: app).contains(expected)
    }

    func waitForNavigationDebug(equals expected: String, in app: XCUIApplication, timeout: TimeInterval = 3) -> Bool {
        let element = app.descendants(matching: .any)["markdown-demo-navigation-debug"]
        guard waitForExistingElement(element, timeout: min(2, timeout)) else {
            return false
        }
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if navigationDebug(in: app) == expected {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return navigationDebug(in: app) == expected
    }

    func waitForEditStateDebug(containing expected: String, in app: XCUIApplication, timeout: TimeInterval = 3) -> Bool {
        let element = app.descendants(matching: .any)["markdown-demo-edit-state-debug"]
        guard waitForExistingElement(element, timeout: min(2, timeout)) else {
            return false
        }
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if editStateDebug(in: app).contains(expected) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return editStateDebug(in: app).contains(expected)
    }

    func revealNavigationTarget(
        in app: XCUIApplication,
        occurrenceIndex: Int,
        advancing: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let identifier = advancing ? "markdown-action-navigation-next-target" : "markdown-action-navigation-reveal-target"
        let button = app.buttons[identifier]
        XCTAssertTrue(waitForExistingElement(button, timeout: 2), "Missing navigation reveal control \(identifier)", file: file, line: line)
        button.click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "reveal completed navigationIndex=\(occurrenceIndex)", in: app, timeout: 3),
            "Navigation target reveal did not complete. Debug: \(editStateDebug(in: app))",
            file: file,
            line: line
        )
    }

    func clearNavigationState(
        in app: XCUIApplication,
        navigationIndex: Int? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let button = app.buttons["markdown-action-navigation-clear-state"]
        XCTAssertTrue(waitForExistingElement(button, timeout: 2), "Missing navigation clear control", file: file, line: line)
        button.click()
        let expectedDebug = navigationIndex.map {
            "selection completed navigationIndex=\($0)"
        } ?? "selection completed navigationIndex="
        XCTAssertTrue(
            waitForEditStateDebug(containing: expectedDebug, in: app, timeout: 3),
            "Navigation clear did not complete. Debug: \(editStateDebug(in: app))",
            file: file,
            line: line
        )
    }

    func restoreNavigationFixture(
        expecting expectedDebug: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let button = app.buttons["markdown-action-navigation-reset-fixture"]
        XCTAssertTrue(waitForExistingElement(button, timeout: 2), "Missing fixture reset control", file: file, line: line)
        button.click()
        XCTAssertTrue(
            waitForNavigationDebug(equals: expectedDebug, in: app, timeout: 3),
            "Fixture did not restore after reset. Debug: \(navigationDebug(in: app))",
            file: file,
            line: line
        )
    }

    func revealSingleElementTarget(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let button = app.buttons["markdown-action-lifecycle-reveal-target"]
        XCTAssertTrue(waitForExistingElement(button, timeout: 2), "Missing lifecycle reveal control", file: file, line: line)
        button.click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "reveal completed", in: app, timeout: 3),
            "Lifecycle target reveal did not complete. Debug: \(editStateDebug(in: app))",
            file: file,
            line: line
        )
    }

    func assertExpectedState(
        for element: MarkdownElementCase,
        app: XCUIApplication,
        editor: XCUIElement,
        targetBox: RenderElementBox? = nil,
        allowsMutatedSource: Bool = false,
        tableExpectedState: MarkdownTableExpectedState = .structuredControls,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            waitForExpectedState(
                for: element,
                app: app,
                editor: editor,
                targetBox: targetBox,
                allowsMutatedSource: allowsMutatedSource,
                tableExpectedState: tableExpectedState,
                timeout: 3
            ),
            "\(element.title) should enter source edit state. Pointer: \(pointerClickDebug(in: app)) Selection: \(selectionDebug(in: app)) Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
    }

    func assertAnyEditableState(
        app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            waitForAnyActiveRenderBox(in: app, timeout: 3),
            "Expected an active editable render box. Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
    }

    func assertEditableStateIfTargetStillRendered(
        for element: MarkdownElementCase,
        app: XCUIApplication,
        targetBox: RenderElementBox,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let selection = currentSelectionDebug(in: app)
        let targetBoxAtSelection = renderBoxesSnapshot(in: app).boxes.first { box in
            box.kind == element.kind
                && (
                    box.isSameElement(as: targetBox)
                        || box.overlapsStorageRange(with: targetBox)
                        || box.isNear(targetBox)
                )
                && (
                    selection.map { box.storageRange.containsLocation($0.storageRange.location) } ?? false
                        || selection.map { box.displayRange.containsLocation($0.displayRange.location) } ?? false
                )
        }
        guard targetBoxAtSelection != nil else {
            return
        }
        assertAnyEditableState(app: app, file: file, line: line)
    }

    func assertPreviousTableSourceMode(
        for tableElement: MarkdownElementCase,
        before targetBox: RenderElementBox,
        in editor: XCUIElement,
        app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        assertPreviousSourceMode(
            for: tableElement,
            before: targetBox,
            in: editor,
            app: app,
            file: file,
            line: line
        )
    }

    func assertPreviousSourceMode(
        for element: MarkdownElementCase,
        before targetBox: RenderElementBox,
        in editor: XCUIElement,
        app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            waitForPreviousSourceMode(
                for: element,
                before: targetBox,
                in: editor,
                app: app,
                timeout: 3
            ),
            "Expected previous \(element.title) to enter source mode. Selection: \(selectionDebug(in: app)) Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
    }

    func assertDeletedLineBreakBetweenPreviousElementAndTarget(
        previous: MarkdownElementCase,
        target: MarkdownElementCase,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let joinedSourcePrefix = escapedDebugText(previous.source + target.sourceStartProbe)
        XCTAssertTrue(
            waitForNavigationDebug(containing: joinedSourcePrefix, in: app, timeout: 3),
            "Expected Delete to remove the line break after \(previous.title). Expected joined source prefix: \(joinedSourcePrefix). Debug: \(navigationDebug(in: app))",
            file: file,
            line: line
        )
    }

    func assertNoSourcePreviewVisibleAfterDelete(
        for previous: MarkdownElementCase,
        in editor: XCUIElement,
        app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let value = editorValue(editor)
        XCTAssertFalse(
            value.contains("Preview\n"),
            "Expected Delete source reveal for \(previous.title) to hide source preview. Value: \(value) Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
    }

    func assertSelectionStorageLocation(
        in app: XCUIApplication,
        equals expectedLocation: Int,
        tolerance: Int = 0,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            waitForSelectionDebug(in: app) { selection in
                abs(selection.storageRange.location - expectedLocation) <= tolerance
                    && selection.storageRange.length == 0
            },
            "Expected storage selection at \(expectedLocation). Debug: \(selectionDebug(in: app))",
            file: file,
            line: line
        )
    }

    func assertSelectionAfterDeletingPreviousCharacter(
        in app: XCUIApplication,
        from previousSelection: MarkdownSelectionDebug,
        targetBox: RenderElementBox,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let expectedDisplayLocation = max(0, previousSelection.displayRange.location - 1)
        let expectedSelectionStorageLocation = max(0, previousSelection.storageRange.location - 1)
        let expectedStorageLocation = max(0, targetBox.storageRange.location - 1)
        XCTAssertTrue(
            waitForSelectionDebug(in: app) { selection in
                guard selection.displayRange.length == 0,
                      selection.storageRange.length == 0 else {
                    return false
                }
                let inlineSourceRevealAtTargetStart = targetBox.isInlineSourceBackedKind
                    && selection.storageRange.location == targetBox.storageRange.location
                    && (currentWYSIWYGStateDebug(in: app)?.derivedDisplayState.contains("sourceReveal") == true)
                return selection.storageRange.location == expectedStorageLocation
                    || selection.storageRange.location == expectedSelectionStorageLocation
                    || inlineSourceRevealAtTargetStart
                    || selection.displayRange.location == expectedDisplayLocation
            },
            "Expected Delete selection at storage \(expectedStorageLocation), current-mapped storage \(expectedSelectionStorageLocation), inline source reveal start \(targetBox.storageRange.location), or display \(expectedDisplayLocation). Debug: \(selectionDebug(in: app))",
            file: file,
            line: line
        )
    }

    private func waitForPreviousSourceMode(
        for element: MarkdownElementCase,
        before targetBox: RenderElementBox,
        in editor: XCUIElement,
        app: XCUIApplication,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if previousSourceModeIsVisible(
                for: element,
                before: targetBox,
                in: editor,
                app: app
            ) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return previousSourceModeIsVisible(
            for: element,
            before: targetBox,
            in: editor,
            app: app
        )
    }

    private func previousSourceModeIsVisible(
        for element: MarkdownElementCase,
        before targetBox: RenderElementBox,
        in editor: XCUIElement,
        app: XCUIApplication
    ) -> Bool {
        if element.isTable {
            guard let state = currentWYSIWYGStateDebug(in: app),
                  !state.editState.contains("wholeTableSourceEditing"),
                  state.editState.contains("tableCellEditing") || state.editState.contains("tableSelection") else {
                return false
            }
            return currentSelectionDebug(in: app).map {
                $0.storageRange.length == 0
                    && $0.storageRange.location <= targetBox.storageRange.location
            } ?? false
        }
        let value = editorValue(editor)
        return (value.contains(element.sourceStartProbe) || value.contains(element.sourceProbe))
            && (currentSelectionDebug(in: app).map {
                $0.storageRange.length == 0
                    && $0.storageRange.location <= targetBox.storageRange.location
            } ?? false)
    }

    func assertSelectionStorageLocation(
        in app: XCUIApplication,
        inside range: NSRange,
        beforeRangeEnd: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            waitForSelectionDebug(in: app) { selection in
                let location = selection.storageRange.location
                let upperBound = NSMaxRange(range)
                let isInside = location >= range.location && location <= upperBound
                let isBeforeEnd = !beforeRangeEnd || location < upperBound
                return isInside && isBeforeEnd && selection.storageRange.length == 0
            },
            "Expected storage selection inside \(range). Debug: \(selectionDebug(in: app))",
            file: file,
            line: line
        )
    }

    func paste(_ text: String, in app: XCUIApplication) {
        NSPasteboard.general.declareTypes([.string], owner: nil)
        XCTAssertTrue(NSPasteboard.general.setString(text, forType: .string))
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        app.typeKey("v", modifierFlags: .command)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }

    func filteredElements() -> [MarkdownElementCase] {
        guard let raw = uiTestFilterValue(
            environmentKey: "MARKDOWN_UI_TEST_ELEMENTS",
            argumentName: "ui-test-elements"
        ),
              !raw.isEmpty else {
            return MarkdownElementCase.all
        }
        let identifiers = Set(raw.split(separator: ",").map(String.init))
        return MarkdownElementCase.all.filter { identifiers.contains($0.identifier) }
    }

    func filteredOtherElements(excluding element: MarkdownElementCase) -> [MarkdownElementCase] {
        let all = MarkdownElementCase.all.filter { $0 != element }
        guard let raw = uiTestFilterValue(
            environmentKey: "MARKDOWN_UI_OTHER_ELEMENTS",
            argumentName: "ui-test-other-elements"
        ),
              !raw.isEmpty else {
            return all
        }
        let identifiers = Set(raw.split(separator: ",").map(String.init))
        return all.filter { identifiers.contains($0.identifier) }
    }

    private func uiTestFilterValue(environmentKey: String, argumentName: String) -> String? {
        if let raw = ProcessInfo.processInfo.environment[environmentKey], !raw.isEmpty {
            return raw
        }
        let prefix = "--\(argumentName)="
        let arguments = ProcessInfo.processInfo.arguments
        for (index, argument) in arguments.enumerated() {
            if argument.hasPrefix(prefix) {
                return String(argument.dropFirst(prefix.count))
            }
            if argument == "--\(argumentName)",
               arguments.indices.contains(index + 1) {
                return arguments[index + 1]
            }
        }
        return nil
    }

    func escapedDebugText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    private func waitForExistingElement(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        element.exists || element.waitForExistence(timeout: timeout)
    }

    private func textValue(of element: XCUIElement) -> String {
        guard element.exists else {
            return ""
        }
        if let value = element.value as? String, !value.isEmpty {
            return value
        }
        return element.label
    }

    private enum ScreenshotYOrigin: String {
        case topLeft
        case bottomLeft
    }

    private struct ScreenshotVisualSummary {
        let yOrigin: ScreenshotYOrigin
        let sampleCount: Int
        let brightPixelCount: Int
        let estimatedBrightPixelCount: Int
        let brightRatio: Double
        let brightBounds: CGRect?

        var debugDescription: String {
            let boundsDescription = brightBounds.map {
                String(format: "%.1f,%.1f,%.1f,%.1f", $0.origin.x, $0.origin.y, $0.width, $0.height)
            } ?? "none"
            return String(
                format: "origin=%@ samples=%d bright=%d estimatedBright=%d ratio=%.4f bounds=%@",
                yOrigin.rawValue,
                sampleCount,
                brightPixelCount,
                estimatedBrightPixelCount,
                brightRatio,
                boundsDescription
            )
        }
    }

    private func bestScreenshotVisualSummary(
        in logicalRect: CGRect,
        screenshot: XCUIScreenshot,
        elementSize: CGSize
    ) -> ScreenshotVisualSummary? {
        let topLeft = screenshotVisualSummary(
            in: logicalRect,
            screenshot: screenshot,
            elementSize: elementSize,
            yOrigin: .topLeft
        )
        let bottomLeft = screenshotVisualSummary(
            in: logicalRect,
            screenshot: screenshot,
            elementSize: elementSize,
            yOrigin: .bottomLeft
        )
        switch (topLeft, bottomLeft) {
        case let (top?, bottom?):
            return top.estimatedBrightPixelCount >= bottom.estimatedBrightPixelCount ? top : bottom
        case let (top?, nil):
            return top
        case let (nil, bottom?):
            return bottom
        case (nil, nil):
            return nil
        }
    }

    private func screenshotVisualSummary(
        in logicalRect: CGRect,
        screenshot: XCUIScreenshot,
        elementSize: CGSize,
        yOrigin: ScreenshotYOrigin
    ) -> ScreenshotVisualSummary? {
        guard let bitmap = NSBitmapImageRep(data: screenshot.pngRepresentation),
              bitmap.pixelsWide > 0,
              bitmap.pixelsHigh > 0,
              elementSize.width > 0,
              elementSize.height > 0 else {
            return nil
        }

        let scaleX = CGFloat(bitmap.pixelsWide) / elementSize.width
        let scaleY = CGFloat(bitmap.pixelsHigh) / elementSize.height
        let pixelY: CGFloat
        switch yOrigin {
        case .topLeft:
            pixelY = logicalRect.minY * scaleY
        case .bottomLeft:
            pixelY = (elementSize.height - logicalRect.maxY) * scaleY
        }
        let unclamped = CGRect(
            x: logicalRect.minX * scaleX,
            y: pixelY,
            width: logicalRect.width * scaleX,
            height: logicalRect.height * scaleY
        ).integral
        let bounds = CGRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
        let pixelRect = unclamped.intersection(bounds)
        guard !pixelRect.isNull, pixelRect.width > 0, pixelRect.height > 0 else {
            return nil
        }

        let step = max(1, Int(max(pixelRect.width, pixelRect.height) / 520))
        let minX = max(0, Int(pixelRect.minX))
        let maxX = min(bitmap.pixelsWide - 1, Int(pixelRect.maxX))
        let minY = max(0, Int(pixelRect.minY))
        let maxY = min(bitmap.pixelsHigh - 1, Int(pixelRect.maxY))

        var sampleCount = 0
        var brightPixelCount = 0
        var brightMinX = Int.max
        var brightMinY = Int.max
        var brightMaxX = Int.min
        var brightMaxY = Int.min

        var y = minY
        while y <= maxY {
            var x = minX
            while x <= maxX {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) {
                    sampleCount += 1
                    let luminance = 0.2126 * color.redComponent
                        + 0.7152 * color.greenComponent
                        + 0.0722 * color.blueComponent
                    let maxChannel = max(color.redComponent, max(color.greenComponent, color.blueComponent))
                    let minChannel = min(color.redComponent, min(color.greenComponent, color.blueComponent))
                    let channelSpread = maxChannel - minChannel
                    if color.alphaComponent > 0.5,
                       luminance > 0.52,
                       channelSpread < 0.45 {
                        brightPixelCount += 1
                        brightMinX = min(brightMinX, x)
                        brightMinY = min(brightMinY, y)
                        brightMaxX = max(brightMaxX, x)
                        brightMaxY = max(brightMaxY, y)
                    }
                }
                x += step
            }
            y += step
        }

        let brightBounds: CGRect?
        if brightPixelCount > 0 {
            brightBounds = CGRect(
                x: CGFloat(brightMinX) / scaleX,
                y: CGFloat(brightMinY) / scaleY,
                width: CGFloat(max(1, brightMaxX - brightMinX)) / scaleX,
                height: CGFloat(max(1, brightMaxY - brightMinY)) / scaleY
            )
        } else {
            brightBounds = nil
        }
        let estimatedBrightPixelCount = brightPixelCount * step * step
        let brightRatio = sampleCount > 0 ? Double(brightPixelCount) / Double(sampleCount) : 0
        return ScreenshotVisualSummary(
            yOrigin: yOrigin,
            sampleCount: sampleCount,
            brightPixelCount: brightPixelCount,
            estimatedBrightPixelCount: estimatedBrightPixelCount,
            brightRatio: brightRatio,
            brightBounds: brightBounds
        )
    }

    private func attachScreenshot(_ screenshot: XCUIScreenshot, name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        testCase.add(attachment)
    }

    private func parseRenderBoxesSnapshot(from rawValue: String) -> RenderBoxesSnapshot {
        RenderBoxesSnapshot(
            boxes: parseRenderBoxes(from: rawValue),
            visibleRect: parseHeaderRect(named: "visible", from: rawValue),
            visibleWindowRect: parseHeaderRect(named: "visibleWindow", from: rawValue),
            scrollOffset: parseHeaderPoint(named: "scroll", from: rawValue) ?? .zero
        )
    }

    private func parseRenderBoxes(from rawValue: String) -> [RenderElementBox] {
        rawValue
            .split(separator: "\n")
            .compactMap { line -> RenderElementBox? in
                guard line.contains("kind="), line.contains("box=") else {
                    return nil
                }
                var fields: [String: String] = [:]
                for part in line.split(separator: ";") {
                    guard let equals = part.firstIndex(of: "=") else {
                        continue
                    }
                    fields[String(part[..<equals])] = String(part[part.index(after: equals)...])
                }
                guard let kind = fields["kind"],
                      let boxValue = fields["box"],
                      let displayRangeValue = fields["displayRange"],
                      let storageRangeValue = fields["storageRange"],
                      let displayRange = parseRange(displayRangeValue),
                      let storageRange = parseRange(storageRangeValue),
                      let rect = parseRect(boxValue) else {
                    return nil
                }
                return RenderElementBox(
                    kind: kind,
                    token: fields["token"].flatMap(Int.init),
                    active: fields["active"] == "1",
                    source: fields["source"] ?? "",
                    display: fields["display"] ?? "",
                    displayRange: displayRange,
                    storageRange: storageRange,
                    rect: rect,
                    textRect: parseRect(fields["textBox"] ?? "") ?? .zero,
                    windowRect: parseRect(fields["windowBox"] ?? ""),
                    windowTextRect: parseRect(fields["windowTextBox"] ?? "")
                )
            }
    }

    private func parseHeaderRect(named name: String, from rawValue: String) -> CGRect? {
        guard let header = rawValue.split(separator: "\n").first else {
            return nil
        }
        let prefix = "\(name)="
        for part in header.split(separator: " ") where part.hasPrefix(prefix) {
            return parseRect(String(part.dropFirst(prefix.count)))
        }
        return nil
    }

    private func parseHeaderPoint(named name: String, from rawValue: String) -> CGPoint? {
        guard let header = rawValue.split(separator: "\n").first else {
            return nil
        }
        let prefix = "\(name)="
        for part in header.split(separator: " ") where part.hasPrefix(prefix) {
            let values = part.dropFirst(prefix.count).split(separator: ",").compactMap { Double($0) }
            guard values.count == 2 else {
                return nil
            }
            return CGPoint(x: CGFloat(values[0]), y: CGFloat(values[1]))
        }
        return nil
    }

    private func waitForSelectionDebug(
        in app: XCUIApplication,
        timeout: TimeInterval = 3,
        satisfying predicate: (MarkdownSelectionDebug) -> Bool
    ) -> Bool {
        let element = app.descendants(matching: .any)["markdown-demo-selection-debug"]
        guard waitForExistingElement(element, timeout: min(2, timeout)) else {
            return false
        }
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let selection = parseSelectionDebug(selectionDebug(in: app)),
               predicate(selection) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return parseSelectionDebug(selectionDebug(in: app)).map(predicate) ?? false
    }

    private func waitForActiveElementKind(
        _ kind: String,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) -> RenderElementBox? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let box = renderBoxesSnapshot(in: app).boxes.first(where: { $0.kind == kind && $0.active }) {
                return box
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return renderBoxesSnapshot(in: app).boxes.first { $0.kind == kind && $0.active }
    }

    private func waitForExpectedState(
        for element: MarkdownElementCase,
        app: XCUIApplication,
        editor: XCUIElement,
        targetBox: RenderElementBox?,
        allowsMutatedSource: Bool,
        tableExpectedState: MarkdownTableExpectedState,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if expectedStateIsSatisfied(
                for: element,
                app: app,
                editor: editor,
                targetBox: targetBox,
                allowsMutatedSource: allowsMutatedSource,
                tableExpectedState: tableExpectedState
            ) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        return expectedStateIsSatisfied(
            for: element,
            app: app,
            editor: editor,
            targetBox: targetBox,
            allowsMutatedSource: allowsMutatedSource,
            tableExpectedState: tableExpectedState
        )
    }

    private func waitForAnyActiveRenderBox(in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if renderBoxesSnapshot(in: app).boxes.contains(where: { $0.active }) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return renderBoxesSnapshot(in: app).boxes.contains(where: { $0.active })
    }

    private func expectedStateIsSatisfied(
        for element: MarkdownElementCase,
        app: XCUIApplication,
        editor: XCUIElement,
        targetBox: RenderElementBox?,
        allowsMutatedSource: Bool,
        tableExpectedState: MarkdownTableExpectedState
    ) -> Bool {
        if element.isTable {
            return tableExpectedStateIsSatisfied(
                tableExpectedState,
                for: element,
                app: app,
                editor: editor,
                targetBox: targetBox
            )
        }

        let boxes = renderBoxesSnapshot(in: app).boxes
        if element.keepsRenderedOnPointerClick,
           tableExpectedState == .structuredControls {
            let state = currentWYSIWYGStateDebug(in: app)
            let boxStillRendered = targetBox.map { target in
                boxes.contains { box in
                    box.kind == element.kind
                        && (
                            box.isSameElement(as: target)
                                || box.overlapsStorageRange(with: target)
                                || box.isNear(target)
                        )
                }
            } ?? boxes.contains { $0.matches(element) }
            let notSourceReveal = state.map {
                !$0.editState.contains("nonTableEditing")
                    && !$0.derivedDisplayState.contains("sourceReveal")
            } ?? true
            return boxStillRendered && notSourceReveal
        }

        if let targetBox {
            if let selection = parseSelectionDebug(selectionDebug(in: app)),
               selection.storageRange.length == 0,
               targetBox.storageRange.containsLocation(selection.storageRange.location),
               editorValue(editor).contains(element.sourceStartProbe) {
                return true
            }
            return boxes.contains { box in
                box.kind == element.kind
                    && box.active
                    && (
                        box.isSameElement(as: targetBox)
                            || box.overlapsStorageRange(with: targetBox)
                            || box.isNear(targetBox)
                    )
            }
        }

        if editorValue(editor).contains(element.sourceProbe) {
            return true
        }

        if boxes.contains(where: { $0.matches(element) && $0.active }) {
            return true
        }

        return allowsMutatedSource && boxes.contains { $0.kind == element.kind && $0.active }
    }

    private func tableExpectedStateIsSatisfied(
        _ expectedState: MarkdownTableExpectedState,
        for element: MarkdownElementCase,
        app: XCUIApplication,
        editor: XCUIElement,
        targetBox: RenderElementBox?
    ) -> Bool {
        let toolbar = app.descendants(matching: .any)["markdown-table-toolbar"]
        let toolbarHost = app.descendants(matching: .any)["markdown-table-toolbar-host"]
        let showSource = app.descendants(matching: .any)["markdown-table-show-source"]
        let toolbarState = app.descendants(matching: .any)["markdown-table-toolbar-state"]
        let state = currentWYSIWYGStateDebug(in: app)
        let debugValue = [selectionDebug(in: app), renderBoxesDebug(in: app)].joined(separator: " ")
        switch expectedState {
        case .structuredControls:
            let rawStructuredTableState = debugValue.contains("tableDisplayMode=structuredEdit")
                && debugValue.contains("cellDisplayMode=renderedCell")
                && debugValue.contains("tableLayoutID=table-")
                && !debugValue.contains("wholeTableSourceEditing")
            let toolbarStateValue = toolbarState.exists
                ? [toolbarState.label, toolbarState.value as? String ?? ""].joined(separator: " ")
                : ""
            let toolbarIsPublished = toolbar.exists
                || toolbarHost.exists
                || showSource.exists
                || toolbarStateValue.contains("Table toolbar: active")
                || debugValue.contains("tableToolbarActive=1")
                || debugValue.contains("publishedTableSelection=id:")
            if rawStructuredTableState && toolbarIsPublished {
                return true
            }
            guard let state,
                  state.hasRenderedTableLayout,
                  state.tableDisplayMode == "structuredEdit",
                  state.cellDisplayMode == "renderedCell" else {
                return false
            }
            return toolbarIsPublished
                && !state.editState.contains("wholeTableSourceEditing")
        case .cellSourceMode:
            guard let state,
                  state.hasRenderedTableLayout,
                  state.tableDisplayMode == "structuredEdit",
                  state.editState.contains("wholeTableSourceEditing") != true else {
                return false
            }
            let isTableCellOrSelection = state.editState.contains("tableCellEditing")
                || state.editState.contains("tableSelection")
                || state.derivedDisplayState.contains("cellSourceReveal")
                || state.derivedDisplayState.contains("structuredEdit")
            guard isTableCellOrSelection else { return false }
            guard let targetBox else { return true }
            return parseSelectionDebug(selectionDebug(in: app)).map { selection in
                selection.storageRange.length == 0
                    && targetBox.storageRange.containsLocation(selection.storageRange.location)
            } ?? false
        case .wholeTableSourceMode:
            let value = editorValue(editor)
            guard value.contains(element.sourceStartProbe) || value.contains(element.sourceProbe) else {
                return false
            }
            guard !toolbar.exists && !showSource.exists else {
                return false
            }
            guard state?.editState.contains("wholeTableSourceEditing") == true,
                  state?.tableDisplayMode == "sourceReveal" else {
                return false
            }
            guard let targetBox else {
                return true
            }
            return parseSelectionDebug(selectionDebug(in: app)).map { selection in
                selection.storageRange.length == 0
                    && targetBox.storageRange.containsLocation(selection.storageRange.location)
            } ?? false
        }
    }

    private func navigationTargetElementBox(
        _ element: MarkdownElementCase,
        marker: String,
        boxes: [RenderElementBox]
    ) -> RenderElementBox? {
        guard let markerBox = boxes.first(where: {
            $0.kind == "htmlBlock"
                && ($0.source.contains(marker) || $0.display.contains(marker))
        }) else {
            return nil
        }
        return boxes
            .filter { $0.matches(element) && $0.rect.midY <= markerBox.rect.midY }
            .max(by: { $0.rect.midY < $1.rect.midY })
    }

    private func parseRect(_ rawValue: String) -> CGRect? {
        let values = rawValue.split(separator: ",").compactMap { Double($0) }
        guard values.count == 4 else {
            return nil
        }
        return CGRect(
            x: CGFloat(values[0]),
            y: CGFloat(values[1]),
            width: CGFloat(values[2]),
            height: CGFloat(values[3])
        )
    }

    private func formatPoint(_ point: CGPoint) -> String {
        String(format: "%.1f,%.1f", Double(point.x), Double(point.y))
    }

    private func formatRect(_ rect: CGRect) -> String {
        String(
            format: "%.1f,%.1f,%.1f,%.1f",
            Double(rect.origin.x),
            Double(rect.origin.y),
            Double(rect.width),
            Double(rect.height)
        )
    }

    private func parseRange(_ rawValue: String) -> NSRange? {
        let values = rawValue.split(separator: ",").compactMap { Int($0) }
        guard values.count == 2 else {
            return nil
        }
        return NSRange(location: values[0], length: values[1])
    }

    private func parseSelectionDebug(_ rawValue: String) -> MarkdownSelectionDebug? {
        let fields = parseDebugFields(rawValue)
        guard let displayValue = fields["display"],
              let storageValue = fields["storage"],
              let lengthsValue = fields["lengths"],
              let displayRange = parseRange(displayValue),
              let storageRange = parseRange(storageValue),
              let lengths = parseRange(lengthsValue) else {
            return nil
        }
        return MarkdownSelectionDebug(
            displayRange: displayRange,
            storageRange: storageRange,
            displayLength: lengths.location,
            storageLength: lengths.length
        )
    }

    private func parseWYSIWYGStateDebug(_ rawValue: String) -> MarkdownWYSIWYGStateDebug? {
        let fields = parseDebugFields(rawValue)
        guard let interactionState = fields["interactionState"],
              let editState = fields["editState"],
              let derivedDisplayState = fields["derivedDisplayState"],
              let transitionReason = fields["transitionReason"],
              let selectionEntryOrigin = fields["origin"] ?? fields["selectionEntryOrigin"] else {
            return nil
        }
        return MarkdownWYSIWYGStateDebug(
            interactionState: interactionState,
            editState: editState,
            derivedDisplayState: derivedDisplayState,
            transitionReason: transitionReason,
            selectionEntryOrigin: selectionEntryOrigin,
            tableLayoutID: normalizedDebugField(fields["tableLayoutID"]),
            tableLayoutGroupCount: parseDebugIntField(fields["tableLayoutGroupCount"]),
            tableDisplayMode: normalizedDebugField(fields["tableDisplayMode"]),
            cellDisplayMode: normalizedDebugField(fields["cellDisplayMode"]),
            layoutRowCount: parseDebugIntField(fields["layoutRowCount"]),
            layoutCellCount: parseDebugIntField(fields["layoutCellCount"]),
            layoutColumnCount: parseDebugIntField(fields["layoutColumnCount"]),
            softBreakCount: parseDebugIntField(fields["softBreakCount"]),
            wrappedCellCount: parseDebugIntField(fields["wrappedCellCount"]),
            overflowCellCount: parseDebugIntField(fields["overflowCellCount"]),
            imageScaleCount: parseDebugIntField(fields["imageScaleCount"]),
            cellLineFragmentCount: parseDebugIntField(fields["cellLineFragmentCount"]),
            verticalAlignment: normalizedDebugField(fields["verticalAlignment"]),
            rowHeightMode: normalizedDebugField(fields["rowHeightMode"])
        )
    }

    private func normalizedDebugField(_ rawValue: String?) -> String? {
        rawValue?.trimmingCharacters(in: CharacterSet(charactersIn: ",;"))
    }

    private func parseDebugIntField(_ rawValue: String?) -> Int? {
        normalizedDebugField(rawValue).flatMap(Int.init)
    }

    private func parseDebugFields(_ rawValue: String) -> [String: String] {
        var fields: [String: String] = [:]
        for part in rawValue.split(separator: " ") {
            guard let equals = part.firstIndex(of: "=") else {
                continue
            }
            let key = String(part[..<equals])
            guard !key.isEmpty else { continue }
            if fields[key] == nil {
                fields[key] = String(part[part.index(after: equals)...])
            }
        }
        return fields
    }

    private func isSafeClickCandidate(
        _ box: RenderElementBox,
        in snapshot: RenderBoxesSnapshot,
        editor: XCUIElement?,
        position: ClickPosition
    ) -> Bool {
        if safeClickableWindowRect(for: box, in: snapshot, position: position) != nil {
            return true
        }
        guard let editor else {
            return false
        }
        return safeClickableLocalRect(for: box, in: snapshot, editor: editor, position: position) != nil
    }

    private func safeClickableWindowRect(
        for box: RenderElementBox,
        in snapshot: RenderBoxesSnapshot,
        position: ClickPosition
    ) -> CGRect? {
        if position == .lineStartMargin,
           let textRect = box.usableWindowTextRect,
           let visibleWindowRect = snapshot.visibleWindowRect {
            let marginRect = CGRect(
                x: visibleWindowRect.minX,
                y: textRect.minY,
                width: max(1, textRect.minX - visibleWindowRect.minX - 8),
                height: textRect.height
            )
            return safeIntersection(of: marginRect, with: visibleWindowRect)
        }
        guard let sourceRect = windowSourceRect(for: box, position: position),
              let visibleWindowRect = snapshot.visibleWindowRect else {
            return nil
        }
        return safeIntersection(of: sourceRect, with: visibleWindowRect)
    }

    private func safeClickableLocalRect(
        for box: RenderElementBox,
        in snapshot: RenderBoxesSnapshot,
        editor: XCUIElement,
        position: ClickPosition
    ) -> CGRect? {
        let visibleRect = snapshot.visibleRect ?? CGRect(origin: .zero, size: editor.frame.size)
        if position == .lineStartMargin {
            let textRect = box.usableTextRect
            let marginRect = CGRect(
                x: visibleRect.minX,
                y: textRect.minY,
                width: max(1, textRect.minX - visibleRect.minX - 8),
                height: textRect.height
            )
            return safeIntersection(of: marginRect, with: visibleRect)
        }
        return safeIntersection(of: localSourceRect(for: box, position: position), with: visibleRect)
    }

    private func localSourceRect(for box: RenderElementBox, position: ClickPosition) -> CGRect {
        switch position {
        case .start, .lineStartMargin:
            return box.usableTextRect
        case .center:
            return box.usableTextRect
        case .end:
            return box.usesBlockRectForEndClick && box.rect.isUsable ? box.rect : box.usableTextRect
        }
    }

    private func windowSourceRect(for box: RenderElementBox, position: ClickPosition) -> CGRect? {
        switch position {
        case .start, .lineStartMargin:
            return box.usableWindowTextRect
        case .center:
            return box.usableWindowTextRect
        case .end:
            if box.usesBlockRectForEndClick,
               let windowRect = box.windowRect,
               windowRect.isUsable {
                return windowRect
            }
            return box.usableWindowTextRect
        }
    }

    private func safeIntersection(of sourceRect: CGRect, with visibleRect: CGRect) -> CGRect? {
        guard sourceRect.isUsable, visibleRect.isUsable else {
            return nil
        }
        let safeVisibleRect = visibleRect.insetBy(dx: 2, dy: 6)
        guard safeVisibleRect.isUsable else {
            return nil
        }
        let clippedRect = sourceRect.intersection(safeVisibleRect)
        guard clippedRect.isUsable else {
            return nil
        }
        let requiredHeight = min(sourceRect.height, max(8, sourceRect.height * 0.45))
        guard clippedRect.height >= requiredHeight else {
            return nil
        }
        return clippedRect
    }
}

enum ClickPosition {
    case start
    case lineStartMargin
    case center
    case end
}

private extension CGRect {
    var isUsable: Bool {
        !isNull
            && !isInfinite
            && origin.x.isFinite
            && origin.y.isFinite
            && width.isFinite
            && height.isFinite
            && width > 0
            && height > 0
    }
}

private extension RenderElementBox {
    var isInlineSourceBackedKind: Bool {
        switch kind {
        case "bold", "italic", "strikethrough", "link", "wikiLink", "inlineCode":
            return true
        default:
            return false
        }
    }

    func hasSameIdentity(as other: RenderElementBox) -> Bool {
        if isSameElement(as: other) {
            return true
        }
        return kind == other.kind
            && displayRange == other.displayRange
            && storageRange == other.storageRange
    }

    func isSameElement(as other: RenderElementBox) -> Bool {
        guard let token, let otherToken = other.token else {
            return false
        }
        return token == otherToken
    }

    func isNear(_ other: RenderElementBox) -> Bool {
        let verticalTolerance = max(44, max(rect.height, other.rect.height) * 1.25)
        let overlapsHorizontally = rect.maxX >= other.rect.minX && other.rect.maxX >= rect.minX
        return abs(rect.midY - other.rect.midY) <= verticalTolerance && overlapsHorizontally
    }

    func overlapsStorageRange(with other: RenderElementBox) -> Bool {
        NSIntersectionRange(storageRange, other.storageRange).length > 0
            || storageRange.location == other.storageRange.location
    }

    func hasStableGeometry(comparedTo other: RenderElementBox) -> Bool {
        kind == other.kind
            && token == other.token
            && displayRange == other.displayRange
            && storageRange == other.storageRange
            && rect.isNearlyEqual(to: other.rect)
            && textRect.isNearlyEqual(to: other.textRect)
    }
}

private extension NSRange {
    func containsLocation(_ location: Int) -> Bool {
        location >= self.location && location <= NSMaxRange(self)
    }
}

private extension MarkdownSelectionDebug {
    func isCollapsedLineStart(before targetBox: RenderElementBox) -> Bool {
        guard displayRange.length == 0,
              storageRange.length == 0 else {
            return false
        }
        let displayDistance = targetBox.displayRange.location - displayRange.location
        let storageDistance = targetBox.storageRange.location - storageRange.location
        return (displayDistance >= 0 && displayDistance <= 32)
            || (storageDistance >= 0 && storageDistance <= 32)
    }
}

private extension CGPoint {
    func isNearlyEqual(to other: CGPoint, tolerance: CGFloat = 0.5) -> Bool {
        abs(x - other.x) <= tolerance
            && abs(y - other.y) <= tolerance
    }
}

private extension CGRect {
    func isNearlyEqual(to other: CGRect, tolerance: CGFloat = 0.5) -> Bool {
        abs(minX - other.minX) <= tolerance
            && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance
            && abs(height - other.height) <= tolerance
    }
}
