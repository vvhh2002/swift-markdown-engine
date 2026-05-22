import AppKit
import XCTest

final class MarkdownEngineDemoUITests: XCTestCase {
    private let features: [DemoFeature] = [
        DemoFeature(identifier: "markdown-tag-heading1", title: "Heading 1"),
        DemoFeature(identifier: "markdown-tag-heading2", title: "Heading 2"),
        DemoFeature(identifier: "markdown-tag-bold", title: "Bold"),
        DemoFeature(identifier: "markdown-tag-italic", title: "Italic"),
        DemoFeature(identifier: "markdown-tag-strikethrough", title: "Strikethrough"),
        DemoFeature(identifier: "markdown-tag-link", title: "Link"),
        DemoFeature(identifier: "markdown-tag-wikiLink", title: "Wiki Link"),
        DemoFeature(identifier: "markdown-tag-inlineCode", title: "Inline Code"),
        DemoFeature(identifier: "markdown-tag-codeBlock", title: "Code Block"),
        DemoFeature(identifier: "markdown-tag-blockquote", title: "Blockquote"),
        DemoFeature(identifier: "markdown-tag-unorderedList", title: "Unordered List"),
        DemoFeature(identifier: "markdown-tag-orderedList", title: "Ordered List"),
        DemoFeature(identifier: "markdown-tag-taskList", title: "Task List"),
        DemoFeature(identifier: "markdown-tag-table", title: "Table"),
        DemoFeature(identifier: "markdown-tag-image", title: "Image"),
        DemoFeature(identifier: "markdown-tag-horizontalRule", title: "Horizontal Rule"),
        DemoFeature(identifier: "markdown-tag-mermaid", title: "Mermaid")
    ]
    private let representativeSampleFixtures: [RepresentativeMarkdownFixture] = [
        RepresentativeMarkdownFixture(identifier: "markdown-test", visibleProbe: "Sample Fixture: Markdown Test"),
        RepresentativeMarkdownFixture(identifier: "markdown-format-cjk", visibleProbe: "CJK probe"),
        RepresentativeMarkdownFixture(identifier: "markdown-reference", visibleProbe: "Footnote probe"),
        RepresentativeMarkdownFixture(identifier: "table-editing", visibleProbe: "cell4"),
        RepresentativeMarkdownFixture(identifier: "draw-diagrams", visibleProbe: "Sample Fixture: Draw Diagrams"),
        RepresentativeMarkdownFixture(identifier: "use-images", visibleProbe: "Image setup")
    ]
    private let editStateCases: [EditStateCase] = [
        EditStateCase(identifier: "heading1", title: "Heading 1", renderedProbe: "Lifecycle H1 Heading", sourceProbe: "# Lifecycle H1 Heading", hiddenSourceProbe: "# "),
        EditStateCase(
            identifier: "heading2",
            title: "Heading 2",
            renderedProbe: "Lifecycle H2 Heading",
            sourceProbe: "## Lifecycle H2 Heading",
            hiddenSourceProbe: "## ",
            activationOffsets: [
                CGVector(dx: 0.08, dy: 0.28),
                CGVector(dx: 0.18, dy: 0.30),
                CGVector(dx: 0.28, dy: 0.34),
                CGVector(dx: 0.12, dy: 0.40)
            ]
        ),
        EditStateCase(identifier: "bold", title: "Bold", renderedProbe: "Lifecycle bold", sourceProbe: "**Lifecycle bold**", hiddenSourceProbe: "**"),
        EditStateCase(identifier: "italic", title: "Italic", renderedProbe: "Lifecycle italic", sourceProbe: "*Lifecycle italic*", hiddenSourceProbe: "*"),
        EditStateCase(identifier: "strikethrough", title: "Strikethrough", renderedProbe: "Lifecycle strikethrough", sourceProbe: "~~Lifecycle strikethrough~~", hiddenSourceProbe: "~~"),
        EditStateCase(identifier: "link", title: "Link", renderedProbe: "Lifecycle link", sourceProbe: "[Lifecycle link](https://example.com/lifecycle)", hiddenSourceProbe: "https://example.com/lifecycle"),
        EditStateCase(identifier: "wikiLink", title: "Wiki Link", renderedProbe: "Lifecycle Wiki", sourceProbe: "[[Lifecycle Wiki|lifecycle-wiki]]", hiddenSourceProbe: "[["),
        EditStateCase(identifier: "inlineCode", title: "Inline Code", renderedProbe: "lifecycleCode()", sourceProbe: "`lifecycleCode()`", hiddenSourceProbe: "`"),
        EditStateCase(identifier: "codeBlock", title: "Code Block", renderedProbe: "let lifecycle", sourceProbe: "```swift", hiddenSourceProbe: "```swift", activationOffsets: [CGVector(dx: 0.28, dy: 0.18), CGVector(dx: 0.45, dy: 0.22)]),
        EditStateCase(identifier: "blockquote", title: "Blockquote", renderedProbe: "Lifecycle blockquote", sourceProbe: "> Lifecycle blockquote", hiddenSourceProbe: "> Lifecycle blockquote"),
        EditStateCase(identifier: "unorderedList", title: "Unordered List", renderedProbe: "Lifecycle unordered", sourceProbe: "+ Lifecycle unordered", hiddenSourceProbe: "+ Lifecycle unordered"),
        EditStateCase(identifier: "orderedList", title: "Ordered List", renderedProbe: "Lifecycle ordered second", sourceProbe: "1. Lifecycle ordered second", hiddenSourceProbe: "1. Lifecycle ordered second", activationOffsets: [CGVector(dx: 0.28, dy: 0.20), CGVector(dx: 0.45, dy: 0.22)]),
        EditStateCase(identifier: "taskList", title: "Task List", renderedProbe: "Lifecycle task", sourceProbe: "- [ ] Lifecycle task", hiddenSourceProbe: "- [ ] Lifecycle task"),
        EditStateCase(identifier: "table", title: "Table", renderedProbe: "Option", sourceProbe: "| Option | Value |", hiddenSourceProbe: "| ", activationOffsets: [CGVector(dx: 0.22, dy: 0.17), CGVector(dx: 0.46, dy: 0.20), CGVector(dx: 0.34, dy: 0.24)]),
        EditStateCase(identifier: "image", title: "Image", renderedProbe: "Lifecycle image", sourceProbe: "![Lifecycle image]", hiddenSourceProbe: "![", activationOffsets: [CGVector(dx: 0.34, dy: 0.22), CGVector(dx: 0.50, dy: 0.26)]),
        EditStateCase(identifier: "horizontalRule", title: "Horizontal Rule", renderedProbe: "Before edit lifecycle", sourceProbe: "---", hiddenSourceProbe: "---", activationOffsets: [CGVector(dx: 0.45, dy: 0.16), CGVector(dx: 0.25, dy: 0.18)], keyboardMoveKey: XCUIKeyboardKey.rightArrow),
        EditStateCase(identifier: "mermaid", title: "Mermaid", renderedProbe: "Lifecycle", sourceProbe: "```mermaid", hiddenSourceProbe: "```mermaid", activationOffsets: [CGVector(dx: 0.30, dy: 0.18), CGVector(dx: 0.48, dy: 0.23)])
    ]
    private let defaultElementEndClickCases: [DefaultElementEndClickCase] = [
        DefaultElementEndClickCase(
            identifier: "heading1",
            title: "Heading 1",
            kind: "heading1",
            source: "# MarkdownEngine",
            displayProbe: "MarkdownEngine"
        ),
        DefaultElementEndClickCase(
            identifier: "heading2",
            title: "Heading 2",
            kind: "heading2",
            source: "## Inline Styles",
            displayProbe: "Inline Styles"
        ),
        DefaultElementEndClickCase(
            identifier: "bold",
            title: "Bold",
            kind: "bold",
            source: "**Bold sample**",
            inactiveExpectedTextAfterMarker: "**Bold sample\(DefaultElementEndClickCase.marker)**",
            displayProbe: "Bold sample"
        ),
        DefaultElementEndClickCase(
            identifier: "italic",
            title: "Italic",
            kind: "italic",
            source: "*Italic sample*",
            inactiveExpectedTextAfterMarker: "*Italic sample\(DefaultElementEndClickCase.marker)*",
            displayProbe: "Italic sample"
        ),
        DefaultElementEndClickCase(
            identifier: "strikethrough",
            title: "Strikethrough",
            kind: "strikethrough",
            source: "~~Strikethrough sample~~",
            inactiveExpectedTextAfterMarker: "~~Strikethrough sample\(DefaultElementEndClickCase.marker)~~",
            displayProbe: "Strikethrough sample"
        ),
        DefaultElementEndClickCase(
            identifier: "link",
            title: "Link",
            kind: "link",
            source: "[Link sample](https://example.com)",
            inactiveExpectedTextAfterMarker: "[Link sample\(DefaultElementEndClickCase.marker)](https://example.com)",
            displayProbe: "Link sample"
        ),
        DefaultElementEndClickCase(
            identifier: "wikiLink",
            title: "Wiki Link",
            kind: "wikiLink",
            source: "[[Wiki sample|demo-wiki]]",
            inactiveExpectedTextAfterMarker: "[[Wiki sample\(DefaultElementEndClickCase.marker)|demo-wiki]]",
            inactiveExpectedVisibleTextAfterMarker: "[[Wiki sample\(DefaultElementEndClickCase.marker)]]",
            activeExpectedVisibleTextAfterMarker: "[[Wiki sample\(DefaultElementEndClickCase.marker)]]",
            displayProbe: "Wiki sample"
        ),
        DefaultElementEndClickCase(
            identifier: "inlineCode",
            title: "Inline Code",
            kind: "inlineCode",
            source: "`Standalone code`",
            inactiveExpectedTextAfterMarker: "`Standalone code\(DefaultElementEndClickCase.marker)`",
            displayProbe: "Standalone code"
        ),
        DefaultElementEndClickCase(
            identifier: "blockquote",
            title: "Blockquote",
            kind: "blockQuote",
            source: "> Blockquote sample",
            displayProbe: "Blockquote sample"
        ),
        DefaultElementEndClickCase(
            identifier: "unorderedList",
            title: "Unordered List",
            kind: "unorderedListItem",
            source: "  - Nested unordered item",
            sourceProbe: "Nested unordered item",
            displayProbe: "Nested unordered item"
        ),
        DefaultElementEndClickCase(
            identifier: "orderedList",
            title: "Ordered List",
            kind: "orderedListItem",
            source: "1. Ordered continuation",
            displayProbe: "Ordered continuation"
        ),
        DefaultElementEndClickCase(
            identifier: "taskList",
            title: "Task List",
            kind: "taskListItem",
            source: "- [ ] Open task",
            displayProbe: "Open task"
        ),
        DefaultElementEndClickCase(
            identifier: "horizontalRule",
            title: "Horizontal Rule",
            kind: "horizontalRule",
            source: "---",
            displayProbe: nil
        ),
        DefaultElementEndClickCase(
            identifier: "codeBlock",
            title: "Code Block",
            kind: "codeBlock",
            source: """
            ```swift
            let sample = "code block"
            print(sample)
            ```
            """,
            sourceProbe: "```swift",
            displayProbe: "print(sample)"
        ),
        DefaultElementEndClickCase(
            identifier: "table",
            title: "Table",
            kind: "table",
            source: """
            | Option | Description |
            | ------ | ----------- |
            | data | path to data files |
            | engine | template processor |
            """,
            sourceProbe: "| Option | Description |",
            displayProbe: "template processor"
        ),
        DefaultElementEndClickCase(
            identifier: "image",
            title: "Image",
            kind: "image",
            source: "![Image sample](https://octodex.github.com/images/minion.png \"Image sample\")",
            displayProbe: nil
        ),
        DefaultElementEndClickCase(
            identifier: "mermaid",
            title: "Mermaid",
            kind: "mermaid",
            source: """
            ```mermaid
            graph TD
              A[Demo] --> B[Rendered placeholder]
            ```
            """,
            sourceProbe: "```mermaid",
            displayProbe: nil
        )
    ]
    private let emptyLineBetweenElementCombinations: [EmptyLineBetweenElementCombination] = [
        EmptyLineBetweenElementCombination(beforeIdentifier: "heading1", afterIdentifier: "heading2"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "heading2", afterIdentifier: "bold"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "bold", afterIdentifier: "italic"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "italic", afterIdentifier: "strikethrough"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "strikethrough", afterIdentifier: "link"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "link", afterIdentifier: "wikiLink"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "wikiLink", afterIdentifier: "inlineCode"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "inlineCode", afterIdentifier: "blockquote"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "blockquote", afterIdentifier: "unorderedList"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "unorderedList", afterIdentifier: "orderedList"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "orderedList", afterIdentifier: "taskList"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "taskList", afterIdentifier: "table"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "table", afterIdentifier: "image"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "image", afterIdentifier: "horizontalRule"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "horizontalRule", afterIdentifier: "codeBlock"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "codeBlock", afterIdentifier: "mermaid"),
        EmptyLineBetweenElementCombination(beforeIdentifier: "mermaid", afterIdentifier: "heading1")
    ]
    private let deletePreviousTargetLine = "DELETE_BACKSPACE_TARGET"
    private let emptyLineBeforeLine = "Before empty line input"
    private let emptyLineAfterLine = "After empty line input"

    override func setUpWithError() throws {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Dismiss warning notifications") { element in
            let warningLabels = ["警告", "Warning", "Alert"]
            let looksLikeWarning = warningLabels.contains(element.label) || warningLabels.contains(element.identifier)
            guard looksLikeWarning else {
                return false
            }

            let buttonNames = [
                "OK", "Ok", "Close", "Dismiss", "Cancel",
                "确定", "好", "关闭", "取消",
                "action-button-1", "action-button-2", "action-button-3"
            ]
            for name in buttonNames {
                let button = element.buttons[name].firstMatch
                if button.exists {
                    button.click()
                    return true
                }
            }

            let firstButton = element.buttons.firstMatch
            if firstButton.exists {
                firstButton.click()
                return true
            }
            return looksLikeWarning
        }
    }

    func testDemoRendersMarkdownTagsInMemoryScreenshot() throws {
        let app = launchDemo()
        let window = try demoWindow(in: app)

        XCTAssertTrue(app.staticTexts["MarkdownEngine Demo"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Tags"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.scrollViews.firstMatch.waitForExistence(timeout: 2))
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 2))

        for feature in features {
            XCTAssertTrue(
                button(for: feature, in: app).waitForExistence(timeout: 2),
                "Missing visible demo control for \(feature.title)"
            )
        }

        let screenshot = window.screenshot()
        try assertScreenshotHasVisibleContent(screenshot, context: "initial markdown demo")
    }

    func testTagButtonsUpdateEditorAndScreenshotsWithoutPersistingImages() throws {
        let app = launchDemo()
        let window = try demoWindow(in: app)
        let characterCount = characterCountElement(in: app)
        var previousCount = try readCharacterCount(from: characterCount)
        var previousScreenshot = window.screenshot().pngRepresentation

        for feature in features {
            let button = button(for: feature, in: app)
            XCTAssertTrue(button.waitForExistence(timeout: 2), "Missing \(feature.title) button")
            button.click()

            XCTAssertTrue(
                waitForStatus("Inserted \(feature.title)", in: app),
                "Status did not update after clicking \(feature.title)"
            )

            let nextCount = try readCharacterCount(from: characterCount)
            XCTAssertGreaterThan(nextCount, previousCount, "\(feature.title) did not append markdown")
            previousCount = nextCount

            // Keep screenshots entirely in memory: do not attach them and do not
            // write pngRepresentation to disk.
            let screenshot = window.screenshot()
            try assertScreenshotHasVisibleContent(screenshot, context: feature.title)
            XCTAssertNotEqual(
                screenshot.pngRepresentation,
                previousScreenshot,
                "Screenshot did not change after clicking \(feature.title)"
            )
            previousScreenshot = screenshot.pngRepresentation
        }
    }

    func testResetRestoresTheDemoDocument() throws {
        let app = launchDemo()
        _ = try demoWindow(in: app)
        let characterCount = characterCountElement(in: app)
        let initialCount = try readCharacterCount(from: characterCount)

        button(for: DemoFeature(identifier: "markdown-tag-table", title: "Table"), in: app).click()
        XCTAssertTrue(waitForStatus("Inserted Table", in: app))
        XCTAssertGreaterThan(try readCharacterCount(from: characterCount), initialCount)

        resetButton(in: app).click()
        XCTAssertTrue(waitForStatus("Ready", in: app))
        XCTAssertEqual(try readCharacterCount(from: characterCount), initialCount)
    }

    func testTableToolbarResizesTheActiveTable() throws {
        try runTableToolbarResizeScenario()
    }

    func testLoadsRepresentativeSampleFixtures() throws {
        for fixture in representativeSampleFixtures {
            let app = launchDemo(extraArguments: ["--ui-testing-sample-fixture=\(fixture.identifier)"])

            _ = try demoWindow(in: app)
            let editor = editorElement(in: app)
            XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing for \(fixture.identifier)")
            XCTAssertTrue(
                waitForStatus("Sample Fixture \(fixture.identifier)", in: app),
                "Status did not report fixture load for \(fixture.identifier)"
            )
            XCTAssertTrue(
                waitForEditorValue(containing: fixture.visibleProbe, in: editor, timeout: 4),
                "Representative sample fixture \(fixture.identifier) did not render expected text. Value: \(editorValue(editor))"
            )
            XCTAssertFalse(editorValue(editor).isEmpty, "Representative sample fixture \(fixture.identifier) rendered empty text")

            app.terminate()
        }
    }

    private func runTableToolbarResizeScenario() throws {
        let editCase = try XCTUnwrap(editStateCases.first { $0.identifier == "table" })
        let app = launchDemo(extraArguments: ["--ui-testing-edit-state-case=table"])
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForFixtureLoaded(for: editCase, in: app, editor: editor, timeout: 3),
            "Table fixture did not load. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        let initialCount = try readCharacterCount(from: characterCountElement(in: app))
        clickRenderedBox(for: editCase, in: app, editor: editor)
        XCTAssertTrue(
            waitForEditorValue(notContaining: "|", in: editor, timeout: 1),
            "Table click exposed raw source instead of keeping rendered table state. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        let showSource = app.descendants(matching: .any)["markdown-table-show-source"]
        XCTAssertTrue(showSource.waitForExistence(timeout: 3), "Show Source toolbar button is missing")
        let alignmentControls = app.descendants(matching: .any)["markdown-table-alignment-operations"]
        XCTAssertTrue(alignmentControls.waitForExistence(timeout: 3), "Alignment Operations toolbar button is missing")
        let primaryControlsWidth = alignmentControls.frame.maxX - showSource.frame.minX
        XCTAssertLessThan(
            primaryControlsWidth,
            editor.frame.width * 0.8,
            "Table toolbar controls should remain compact instead of stretching across the editor"
        )

        let sizeControls = app.descendants(matching: .any)["markdown-table-size-controls"]
        XCTAssertTrue(sizeControls.waitForExistence(timeout: 3), "Size Controls toolbar button is missing")
        sizeControls.click()
        let sizeToolbar = app.descendants(matching: .any)["markdown-table-size-toolbar"]
        XCTAssertTrue(sizeToolbar.waitForExistence(timeout: 3), "Size toolbar row is missing")

        let addColumn = app.descendants(matching: .any)["markdown-table-add-column"]
        XCTAssertTrue(addColumn.waitForExistence(timeout: 3), "Add Column toolbar button is missing")
        addColumn.click()

        XCTAssertTrue(
            waitForCharacterCountGreaterThan(initialCount, in: app, timeout: 3),
            "Add Column toolbar action did not resize the table. Value: \(editorValue(editor))"
        )
        XCTAssertTrue(
            waitForEditorValue(notContaining: "|", in: editor, timeout: 1),
            "Table resize exposed raw source instead of staying rendered. Value: \(editorValue(editor))"
        )
    }

    private func runTableToolbarShowSourceScenario() throws {
        let editCase = try XCTUnwrap(editStateCases.first { $0.identifier == "table" })
        let app = launchDemo(extraArguments: ["--ui-testing-edit-state-case=table"])
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForFixtureLoaded(for: editCase, in: app, editor: editor, timeout: 3),
            "Table fixture did not load. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        clickRenderedBox(for: editCase, in: app, editor: editor)
        XCTAssertTrue(
            waitForEditorValue(notContaining: "|", in: editor, timeout: 1),
            "Table click exposed raw source before Show Source. Value: \(editorValue(editor))"
        )

        let showSource = app.descendants(matching: .any)["markdown-table-show-source"]
        XCTAssertTrue(showSource.waitForExistence(timeout: 3), "Show Source toolbar button is missing")
        showSource.click()

        XCTAssertTrue(
            waitForEditorValue(containing: editCase.sourceProbe, in: editor, timeout: 3),
            "Show Source did not expose table markdown. Value: \(editorValue(editor))"
        )
    }

    func testSelectAllThenDeleteClearsDefaultDocument() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-select-all-delete"])
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForEditorValue(containing: "MarkdownEngine", in: editor, timeout: 3),
            "Default document did not load before select-all delete. Value: \(editorValue(editor))"
        )

        let characterCount = characterCountElement(in: app)
        XCTAssertGreaterThan(
            try readCharacterCount(from: characterCount),
            0,
            "Default document should contain text before select-all delete"
        )

        clearSystemWarningIfPresent()
        app.activate()
        // In WYSIWYG mode the first Command-A may select the active element; the second expands to the document.
        app.typeKey("a", modifierFlags: .command)
        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.delete, modifierFlags: [])

        XCTAssertTrue(
            waitForCharacterCount(0, in: characterCount, timeout: 3),
            "Select-all delete did not clear the storage text. Count label: \(characterCount.label) Value: \(editorValue(editor))"
        )
        XCTAssertEqual(
            selectAllDeleteDebug(in: app),
            "Select all delete: text=",
            "Select-all delete did not clear the backing storage text"
        )
        XCTAssertTrue(
            waitForEditorValue(notContaining: "MarkdownEngine", in: editor, timeout: 3),
            "Select-all delete left default document text visible. Value: \(editorValue(editor))"
        )
    }

    func testClickingInactiveDefaultDocumentElementEndsPlacesCaretAtEditModeEnd() throws {
        for elementCase in defaultElementEndClickCasesToRun {
            try runDefaultDocumentElementEndClick(elementCase, initiallyActive: false)
        }
    }

    func testClickingActiveDefaultDocumentElementEndsPlacesCaretAtEditModeEnd() throws {
        for elementCase in defaultElementEndClickCasesToRun {
            try runDefaultDocumentElementEndClick(elementCase, initiallyActive: true)
        }
    }

    private var defaultElementEndClickCasesToRun: [DefaultElementEndClickCase] {
        guard let rawFilter = ProcessInfo.processInfo.environment["DEFAULT_ELEMENT_END_CLICK_CASES"],
              !rawFilter.isEmpty else {
            return defaultElementEndClickCases
        }
        let identifiers = Set(rawFilter.split(separator: ",").map(String.init))
        return defaultElementEndClickCases.filter { identifiers.contains($0.identifier) }
    }

    private func runDefaultDocumentElementEndClick(
        _ elementCase: DefaultElementEndClickCase,
        initiallyActive: Bool
    ) throws {
        let app = launchDemo(extraArguments: [
            "--ui-testing-default-element-end-click",
            "--ui-testing-default-element-end-click-case=\(elementCase.identifier)"
        ])
        defer { app.terminate() }

        let window = try demoWindow(in: app)
        let editor = editorElement(in: app)
        let viewport = editorViewport(in: app, editor: editor)
        let context = "\(initiallyActive ? "active" : "inactive") \(elementCase.title)"
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing for \(context)")
        XCTAssertTrue(viewport.waitForExistence(timeout: 2), "Editor scroll view is missing for \(context)")
        XCTAssertTrue(
            waitForDefaultElementEndClickDebug(containing: escapedDebugText(elementCase.sourceProbe), in: app, timeout: 3) != nil,
            "Default document did not load \(elementCase.title). Debug: \(defaultElementEndClickDebug(in: app)) Value: \(editorValue(editor))"
        )

        lifecycleActionButton("markdown-action-default-element-end-click-clear-state", in: app).click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "selection completed applied=true", in: app, timeout: 2),
            "\(context) source state clear did not complete. Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
        )

        lifecycleActionButton("markdown-action-default-element-end-click-reveal-target", in: app).click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "reveal completed", in: app, timeout: 2),
            "\(context) target reveal did not complete. Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
        )

        var targetBox = try XCTUnwrap(
            waitForDefaultDocumentRenderBox(for: elementCase, in: app, timeout: 3),
            "\(context) render box was not published after reveal. Render boxes: \(renderBoxesDebug(in: app))"
        )

        if initiallyActive {
            lifecycleActionButton("markdown-action-default-element-end-click-activate-target", in: app).click()
            XCTAssertTrue(
                waitForEditStateDebug(containing: "selection completed applied=true", in: app, timeout: 2),
                "\(context) active source selection was not applied. Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
            )
            targetBox = try XCTUnwrap(
                waitForDefaultDocumentRenderBox(for: elementCase, in: app, timeout: 3, activeOnly: true),
                "\(context) did not enter edit mode before the end-click check. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
            )
            lifecycleActionButton("markdown-action-default-element-end-click-reveal-target", in: app).click()
            XCTAssertTrue(
                waitForEditStateDebug(containing: "reveal completed", in: app, timeout: 2),
                "\(context) active target reveal did not complete. Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
            )
            targetBox = try XCTUnwrap(
                waitForDefaultDocumentRenderBox(for: elementCase, in: app, timeout: 3, activeOnly: true),
                "\(context) active render box was not published after reveal. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
            )
        } else {
            XCTAssertFalse(
                targetBox.active,
                "\(context) started with an already active source box. Render boxes: \(renderBoxesDebug(in: app))"
            )
        }

        clickEnd(targetBox, in: editor, viewport: viewport, window: window)
        let activeBox = try XCTUnwrap(
            waitForDefaultDocumentRenderBox(for: elementCase, in: app, timeout: 3, activeOnly: true),
            "\(context) end click did not leave the element in edit mode. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        XCTAssertEqual(
            NSMaxRange(activeBox.storageRange),
            NSMaxRange(targetBox.storageRange),
            "\(context) active source range changed before marker insertion. Render boxes: \(renderBoxesDebug(in: app))"
        )

        pasteText(DefaultElementEndClickCase.marker, in: app, focusedElement: editor)
        XCTAssertTrue(
            waitForEditorValue(containing: DefaultElementEndClickCase.marker, in: editor, timeout: 3),
            "\(context) marker text was not entered into the editor. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        let expected = elementCase.expectedVisibleTextAfterMarker(initiallyActive: initiallyActive)
        XCTAssertTrue(
            waitForEditorValue(containing: expected, in: editor, timeout: 3),
            "\(context) marker did not land at the edit-mode source end. Expected \(expected). Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        XCTAssertFalse(
            editorValue(editor).contains("\(DefaultElementEndClickCase.marker)\(elementCase.sourceProbe)"),
            "\(context) marker landed before the element source instead of after it. Value: \(editorValue(editor))"
        )
    }

    func testClickingInactiveCodeBlockOpensSourceEditingAtClickedBlock() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-code-block-click"])
        let window = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")

        XCTAssertTrue(
            waitForEditorValue(containing: "let sample", in: editor, timeout: 2),
            "Code block fixture did not load"
        )
        XCTAssertFalse(editorValue(editor).contains("```swift"), "Inactive WYSIWYG code block should hide fences before click")

        let beforeClick = window.screenshot()
        try assertScreenshotHasVisibleContent(beforeClick, context: "code block before click")

        window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: 470, dy: 175))
            .click()

        XCTAssertTrue(
            waitForEditorValue(containing: "```swift", in: editor, timeout: 3),
            "Clicking inactive code block did not expose source fences"
        )

        let afterClick = window.screenshot()
        try assertScreenshotHasVisibleContent(afterClick, context: "code block after click")

        let insertionMarker = "CODEBLOCKCLICKTEST"
        pasteText("\n\(insertionMarker)", in: app)
        XCTAssertTrue(
            waitForEditorValue(containing: insertionMarker, in: editor, timeout: 2),
            "Pasted text did not land in the editor after code block click"
        )

        let value = editorValue(editor) as NSString
        let inserted = value.range(of: insertionMarker)
        let openingFence = value.range(of: "```swift")
        XCTAssertNotEqual(inserted.location, NSNotFound)
        XCTAssertNotEqual(openingFence.location, NSNotFound)
        guard inserted.location != NSNotFound,
              openingFence.location != NSNotFound else {
            return
        }
        let closingSearchRange = NSRange(
            location: NSMaxRange(openingFence),
            length: max(0, value.length - NSMaxRange(openingFence))
        )
        let closingFence = value.range(of: "```", options: [], range: closingSearchRange)
        let afterText = value.range(of: "After code block")

        XCTAssertNotEqual(closingFence.location, NSNotFound)
        XCTAssertNotEqual(afterText.location, NSNotFound)
        XCTAssertGreaterThan(inserted.location, openingFence.location)
        XCTAssertLessThan(inserted.location, closingFence.location)
        XCTAssertLessThan(inserted.location, afterText.location)
    }

    func testClickingInactiveHorizontalRuleOpensSourceEditingAtClickedBlock() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-horizontal-rule-click"])
        let window = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")

        XCTAssertTrue(
            waitForEditorValue(containing: "Before horizontal rule", in: editor, timeout: 2),
            "Horizontal rule fixture did not load"
        )
        XCTAssertFalse(editorValue(editor).contains("---"), "Inactive WYSIWYG horizontal rule should hide source marker before click")

        _ = window
        for yOffset in [0.11, 0.14, 0.17, 0.20] {
            editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: yOffset)).click()
            if waitForEditorValue(containing: "---", in: editor, timeout: 0.6) {
                break
            }
        }

        XCTAssertTrue(
            waitForEditorValue(containing: "---", in: editor, timeout: 3),
            "Clicking inactive horizontal rule did not expose source marker"
        )
    }

    func testInsertAndPasteKeepCaretNearEditorCenter() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-caret-centering"])
        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")

        button(for: DemoFeature(identifier: "markdown-tag-heading1", title: "Heading 1"), in: app).click()
        XCTAssertTrue(waitForStatus("Inserted Heading 1", in: app))
        XCTAssertTrue(
            waitForEditorValue(containing: "Inserted H1 Heading", in: editor, timeout: 3),
            "Inserted heading did not land in the editor"
        )
        let insertDelta = try waitForCaretCenteringDelta(reason: "externalAppend", in: app, timeout: 3)
        XCTAssertLessThanOrEqual(abs(insertDelta), 90, "External insert caret is not centered enough")

        let pastedMarker = "CENTERINGPASTETEST"
        pasteText("\n\(pastedMarker)", in: app)
        XCTAssertTrue(
            waitForEditorValue(containing: pastedMarker, in: editor, timeout: 3),
            "Pasted centering marker did not land in the editor"
        )

        let valueAfterTyping = editorValue(editor) as NSString
        let headingRange = valueAfterTyping.range(of: "Inserted H1 Heading")
        let markerRange = valueAfterTyping.range(of: pastedMarker)
        XCTAssertNotEqual(headingRange.location, NSNotFound)
        XCTAssertNotEqual(markerRange.location, NSNotFound)
        XCTAssertGreaterThan(markerRange.location, headingRange.location)

        let pasteDelta = try waitForCaretCenteringDelta(reason: "textDidChange", in: app, timeout: 3)
        XCTAssertLessThanOrEqual(abs(pasteDelta), 90, "Pasted input caret is not centered enough")
    }

    func testHeading1EditStateLifecycle() throws { try runEditStateLifecycle("heading1") }
    func testHeading2EditStateLifecycle() throws { try runEditStateLifecycle("heading2") }
    func testBoldEditStateLifecycle() throws { try runEditStateLifecycle("bold") }
    func testItalicEditStateLifecycle() throws { try runEditStateLifecycle("italic") }
    func testStrikethroughEditStateLifecycle() throws { try runEditStateLifecycle("strikethrough") }
    func testLinkEditStateLifecycle() throws { try runEditStateLifecycle("link") }
    func testWikiLinkEditStateLifecycle() throws { try runEditStateLifecycle("wikiLink") }
    func testInlineCodeEditStateLifecycle() throws { try runEditStateLifecycle("inlineCode") }
    func testCodeBlockEditStateLifecycle() throws { try runEditStateLifecycle("codeBlock") }
    func testBlockquoteEditStateLifecycle() throws { try runEditStateLifecycle("blockquote") }
    func testBlockquoteSourceReturnContinuesQuoteAndKeepsCaretOnNewLine() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-edit-state-case=blockquote"])
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        let editCase = try XCTUnwrap(editStateCases.first { $0.identifier == "blockquote" })
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForFixtureLoaded(for: editCase, in: app, editor: editor, timeout: 3),
            "Blockquote fixture did not load. Value: \(editorValue(editor))"
        )
        XCTAssertTrue(
            exposeSource(for: editCase, in: app, editor: editor),
            "Blockquote did not enter source edit state. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )

        lifecycleActionButton("markdown-action-lifecycle-select-blockquote-end", in: app).click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "selection completed applied=true", in: app, timeout: 1),
            "Blockquote source line-end selection was not applied. Debug: \(editStateDebug(in: app))"
        )
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1),
            "Blockquote source edit state collapsed before Return. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        editor.typeKey(.return, modifierFlags: [])
        let marker = "LIFECYCLEMOVE"
        pasteLifecycleText(
            marker,
            marker: marker,
            editCase: editCase,
            in: app,
            editor: editor
        )

        XCTAssertTrue(
            waitForEditorValue(containing: "\n> \(marker)", in: editor, timeout: 3),
            "Return in active blockquote source did not continue the quote on the next line. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
        )
    }
    func testUnorderedListEditStateLifecycle() throws { try runEditStateLifecycle("unorderedList") }
    func testOrderedListEditStateLifecycle() throws { try runEditStateLifecycle("orderedList") }
    func testTaskListEditStateLifecycle() throws { try runEditStateLifecycle("taskList") }
    func testTableEditStateLifecycle() throws { try runTableToolbarResizeScenario() }
    func testTableToolbarShowSource() throws { try runTableToolbarShowSourceScenario() }
    func testImageEditStateLifecycle() throws { try runEditStateLifecycle("image") }
    func testHorizontalRuleEditStateLifecycle() throws { try runEditStateLifecycle("horizontalRule") }
    func testMermaidEditStateLifecycle() throws { try runEditStateLifecycle("mermaid") }

    func testEditStateMarkedTextDoesNotMoveCaretOrCollapseSource() throws {
        for editCase in editStateCases where editCase.identifier != "table" {
            try runEditStateMarkedTextStability(editCase)
        }
    }

    func testDeleteAtLineStartAfterEachPreviousElementJoinsWithPreviousLine() throws {
        for editCase in editStateCases {
            try runDeleteAtLineStartAfterPreviousElement(editCase)
        }
    }

    func testPlainInputOnEmptyLineInsertsAtCaret() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-empty-line-input"])
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForEmptyLineFixtureLoaded(in: editor, timeout: 3),
            "Empty-line fixture did not load. Value: \(editorValue(editor))"
        )

        lifecycleActionButton("markdown-action-empty-line-select-target", in: app).click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "selection completed applied=true", in: app, timeout: 1),
            "Empty-line target selection was not applied. Debug: \(editStateDebug(in: app))"
        )

        let marker = "EMPTYLINEPLAIN"
        pasteText(marker, in: app, focusedElement: editor)
        XCTAssertTrue(
            waitForEditorValue(containing: marker, in: editor, timeout: 3),
            "Plain input did not land on the empty line. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app))"
        )
        XCTAssertTrue(
            editorValue(editor).contains(emptyLineValue(withInsertedText: marker)),
            "Plain input landed away from the empty line. Value: \(editorValue(editor))"
        )
    }

    func testMarkedTextInputOnEmptyLineKeepsCaretAtMarkedText() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-empty-line-input"])
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForEmptyLineFixtureLoaded(in: editor, timeout: 3),
            "Empty-line fixture did not load. Value: \(editorValue(editor))"
        )

        lifecycleActionButton("markdown-action-empty-line-select-target", in: app).click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "selection completed applied=true", in: app, timeout: 1),
            "Empty-line target selection was not applied before marked text. Debug: \(editStateDebug(in: app))"
        )

        lifecycleActionButton("markdown-action-lifecycle-simulate-ime", in: app).click()
        let debug = try waitForMarkedTextCompletion(in: app, timeout: 2)
        let markedText = "拼"
        XCTAssertTrue(
            waitForEditorValue(containing: markedText, in: editor, timeout: 3),
            "Marked text did not appear on the empty line. Value: \(editorValue(editor)) Debug: \(debug)"
        )
        XCTAssertTrue(
            editorValue(editor).contains(emptyLineValue(withInsertedText: markedText)),
            "Marked text landed away from the empty line. Value: \(editorValue(editor)) Debug: \(debug)"
        )

        let beforeSelection = try XCTUnwrap(lifecyclePair(named: "before", in: debug), "Missing pre-IME selection in debug: \(debug)")
        let selection = try XCTUnwrap(lifecyclePair(named: "selection", in: debug), "Missing post-IME selection in debug: \(debug)")
        let marked = try XCTUnwrap(lifecyclePair(named: "marked", in: debug), "Missing marked range in debug: \(debug)")
        XCTAssertTrue(debug.contains("hasMarked=true"), "Empty-line marked text was not kept as marked text. Debug: \(debug)")
        XCTAssertEqual(marked.location, beforeSelection.location, "Marked text did not start at the empty-line caret. Debug: \(debug)")
        XCTAssertEqual(marked.length, (markedText as NSString).length, "Marked range length does not match the simulated IME text. Debug: \(debug)")
        XCTAssertEqual(selection.location, marked.location + marked.length, "Caret jumped away from the marked text on the empty line. Debug: \(debug)")
        XCTAssertEqual(selection.length, 0, "Marked-text input unexpectedly selected content on the empty line. Debug: \(debug)")
    }

    func testPlainInputOnEmptyLineBetweenElementsInsertsAtCaret() throws {
        for combination in emptyLineBetweenElementCombinations {
            try runPlainInputOnEmptyLineBetweenElements(combination)
        }
    }

    func testMarkedTextInputOnEmptyLineBetweenElementsKeepsCaretAtMarkedText() throws {
        for combination in emptyLineBetweenElementCombinations {
            try runMarkedTextInputOnEmptyLineBetweenElements(combination)
        }
    }

    private func runPlainInputOnEmptyLineBetweenElements(_ combination: EmptyLineBetweenElementCombination) throws {
        let beforeCase = try editStateCase(identifier: combination.beforeIdentifier)
        let afterCase = try editStateCase(identifier: combination.afterIdentifier)
        let context = "\(beforeCase.title) -> \(afterCase.title)"
        let app = launchDemo(extraArguments: emptyLineBetweenElementsArguments(for: combination))
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForEmptyLineBetweenElementsFixtureLoaded(between: beforeCase, and: afterCase, in: app, timeout: 3),
            "\(context) empty-line-between-elements fixture did not load. Value: \(editorValue(editor)) Debug: \(emptyLineDebug(in: app))"
        )

        lifecycleActionButton("markdown-action-empty-line-select-target", in: app).click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "selection completed applied=true", in: app, timeout: 1),
            "\(context) empty-line-between-elements target selection was not applied. Debug: \(editStateDebug(in: app))"
        )

        let marker = " LIFECYCLETEXT "
        pasteText(marker, in: app, focusedElement: editor)
        XCTAssertTrue(
            waitForEditorValue(containing: marker, in: editor, timeout: 3),
            "\(context) plain input did not land in the editor between elements. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app))"
        )
        let storageDebug = try XCTUnwrap(
            waitForEmptyLineDebug(containing: marker, in: app, timeout: 3),
            "\(context) empty-line storage debug did not include plain input. Debug: \(emptyLineDebug(in: app))"
        )
        XCTAssertTrue(
            emptyLineDebug(storageDebug, contains: marker, between: beforeCase, and: afterCase),
            "\(context) plain input landed away from the empty line between elements. Debug: \(storageDebug)"
        )
    }

    private func runMarkedTextInputOnEmptyLineBetweenElements(_ combination: EmptyLineBetweenElementCombination) throws {
        let beforeCase = try editStateCase(identifier: combination.beforeIdentifier)
        let afterCase = try editStateCase(identifier: combination.afterIdentifier)
        let context = "\(beforeCase.title) -> \(afterCase.title)"
        let app = launchDemo(extraArguments: emptyLineBetweenElementsArguments(for: combination))
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForEmptyLineBetweenElementsFixtureLoaded(between: beforeCase, and: afterCase, in: app, timeout: 3),
            "\(context) empty-line-between-elements fixture did not load. Value: \(editorValue(editor)) Debug: \(emptyLineDebug(in: app))"
        )

        lifecycleActionButton("markdown-action-empty-line-select-target", in: app).click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "selection completed applied=true", in: app, timeout: 1),
            "\(context) empty-line-between-elements target selection was not applied before marked text. Debug: \(editStateDebug(in: app))"
        )

        lifecycleActionButton("markdown-action-lifecycle-simulate-ime-commit", in: app).click()
        let debug = try waitForMarkedTextCompletion(in: app, timeout: 2)
        let markedText = "拼"
        XCTAssertTrue(debug.contains("committed=true"), "\(context) marked text was not committed. Debug: \(debug)")
        XCTAssertTrue(
            waitForEditorValue(containing: markedText, in: editor, timeout: 3),
            "\(context) marked text did not appear between elements. Value: \(editorValue(editor)) Debug: \(debug)"
        )
        let storageDebug = try XCTUnwrap(
            waitForEmptyLineDebug(containing: markedText, in: app, timeout: 3),
            "\(context) empty-line storage debug did not include marked text. Debug: \(emptyLineDebug(in: app))"
        )
        XCTAssertTrue(
            emptyLineDebug(storageDebug, contains: markedText, between: beforeCase, and: afterCase),
            "\(context) marked text landed away from the empty line between elements. Value: \(editorValue(editor)) Debug: \(storageDebug)"
        )

        let beforeSelection = try XCTUnwrap(lifecyclePair(named: "before", in: debug), "Missing pre-IME selection in debug: \(debug)")
        let selection = try XCTUnwrap(lifecyclePair(named: "selection", in: debug), "Missing post-IME selection in debug: \(debug)")
        XCTAssertTrue(debug.contains("hasMarked=false"), "\(context) marked text was still active after commit. Debug: \(debug)")
        XCTAssertEqual(selection.location, beforeSelection.location + (markedText as NSString).length, "\(context) caret jumped away after committing marked text between elements. Debug: \(debug)")
        XCTAssertEqual(selection.length, 0, "\(context) committed marked text unexpectedly selected content between elements. Debug: \(debug)")
    }

    private func runEditStateLifecycle(_ identifier: String) throws {
        guard let editCase = editStateCases.first(where: { $0.identifier == identifier }) else {
            XCTFail("Missing edit-state fixture \(identifier)")
            return
        }
        try runEditStateLifecycle(editCase)
    }

    private func runEditStateLifecycle(_ editCase: EditStateCase) throws {
        let app = launchDemo(extraArguments: ["--ui-testing-edit-state-case=\(editCase.identifier)"])
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing for \(editCase.title)")
        XCTAssertTrue(
            waitForFixtureLoaded(for: editCase, in: app, editor: editor, timeout: 3),
            "\(editCase.title) fixture did not load. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        if let hiddenSourceProbe = editCase.hiddenSourceProbe {
            XCTAssertFalse(
                editorValue(editor).contains(hiddenSourceProbe),
                "\(editCase.title) source marker should be hidden before entering edit state"
            )
        }

        XCTAssertTrue(
            exposeSource(for: editCase, in: app, editor: editor),
            "\(editCase.title) did not enter source edit state. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 2),
            "\(editCase.title) source edit state was not stable after entry. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )

        XCTAssertTrue(
            exitSource(for: editCase, in: app, editor: editor, expectsOriginalSourceHidden: true),
            "\(editCase.title) did not exit source edit state after entry. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )

        XCTAssertTrue(resetEditStateFixture(for: editCase, in: app, editor: editor), "\(editCase.title) fixture did not reset before text input")
        XCTAssertTrue(exposeSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not re-enter source edit state before text input")
        pasteLifecycleText(
            " LIFECYCLETEXT ",
            marker: "LIFECYCLETEXT",
            editCase: editCase,
            in: app,
            editor: editor
        )
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1),
            "\(editCase.title) source edit state collapsed after text insertion. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        pasteLifecycleText(
            " **LIFECYCLEELEMENT** ",
            marker: "LIFECYCLEELEMENT",
            editCase: editCase,
            in: app,
            editor: editor
        )
        XCTAssertTrue(
            waitForEditorValue(containing: "LIFECYCLEELEMENT", in: editor, timeout: 3),
            "\(editCase.title) did not accept markdown element input while in edit state. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        XCTAssertTrue(exitSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not exit source edit state after text and element input")

        XCTAssertTrue(resetEditStateFixture(for: editCase, in: app, editor: editor), "\(editCase.title) fixture did not reset before keyboard movement")
        XCTAssertTrue(exposeSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not re-enter source edit state before keyboard movement")
        editor.typeKey(editCase.keyboardMoveKey, modifierFlags: [])
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1),
            "\(editCase.title) source edit state collapsed after keyboard movement. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app))"
        )
        pasteLifecycleText(
            "LIFECYCLEMOVE",
            marker: "LIFECYCLEMOVE",
            editCase: editCase,
            in: app,
            editor: editor
        )
        XCTAssertTrue(exitSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not exit source edit state after keyboard movement")

        XCTAssertTrue(resetEditStateFixture(for: editCase, in: app, editor: editor), "\(editCase.title) fixture did not reset before mouse cursor movement")
        XCTAssertTrue(exposeSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not re-enter source edit state before mouse cursor movement")
        clickRenderedBox(for: editCase, in: app, editor: editor)
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1),
            "\(editCase.title) source edit state collapsed after mouse cursor movement. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app))"
        )
        pasteLifecycleText(
            "LIFECYCLECLICK",
            marker: "LIFECYCLECLICK",
            editCase: editCase,
            in: app,
            editor: editor
        )
        XCTAssertTrue(exitSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not exit source edit state after mouse cursor movement")
    }

    private func runEditStateMarkedTextStability(_ editCase: EditStateCase) throws {
        let app = launchDemo(extraArguments: ["--ui-testing-edit-state-case=\(editCase.identifier)"])
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing for \(editCase.title)")
        XCTAssertTrue(
            waitForFixtureLoaded(for: editCase, in: app, editor: editor, timeout: 3),
            "\(editCase.title) fixture did not load. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        XCTAssertTrue(
            exposeSource(for: editCase, in: app, editor: editor),
            "\(editCase.title) did not enter source edit state before marked text. Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )

        lifecycleActionButton("markdown-action-lifecycle-select-ime-target", in: app).click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "selection completed applied=true", in: app, timeout: 1),
            "\(editCase.title) IME target selection was not applied before marked text. Debug: \(editStateDebug(in: app))"
        )
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1),
            "\(editCase.title) source edit state collapsed after selecting the IME target. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))"
        )

        lifecycleActionButton("markdown-action-lifecycle-simulate-ime", in: app).click()
        let debug = try waitForMarkedTextCompletion(in: app, timeout: 2)
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1),
            "\(editCase.title) source edit state collapsed while marked text was active. Value: \(editorValue(editor)) Debug: \(debug) Render boxes: \(renderBoxesDebug(in: app))"
        )

        let before = try XCTUnwrap(lifecyclePair(named: "before", in: debug), "\(editCase.title) missing before selection in debug: \(debug)")
        let selection = try XCTUnwrap(lifecyclePair(named: "selection", in: debug), "\(editCase.title) missing selection in debug: \(debug)")
        let marked = try XCTUnwrap(lifecyclePair(named: "marked", in: debug), "\(editCase.title) missing marked range in debug: \(debug)")
        XCTAssertTrue(debug.contains("hasMarked=true"), "\(editCase.title) did not keep a marked-text range. Debug: \(debug)")
        XCTAssertEqual(marked.location, before.location, "\(editCase.title) marked range started away from the pre-IME caret. Debug: \(debug)")
        XCTAssertEqual(marked.length, 1, "\(editCase.title) marked text length should match the simulated single CJK character. Debug: \(debug)")
        XCTAssertEqual(selection.location, marked.location + marked.length, "\(editCase.title) caret jumped away from the marked text. Debug: \(debug)")
        XCTAssertEqual(selection.length, 0, "\(editCase.title) marked-text caret unexpectedly selected content. Debug: \(debug)")
    }

    private func runDeleteAtLineStartAfterPreviousElement(_ editCase: EditStateCase) throws {
        let app = launchDemo(extraArguments: ["--ui-testing-delete-previous-case=\(editCase.identifier)"])
        defer { app.terminate() }

        _ = try demoWindow(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing for \(editCase.title)")
        XCTAssertTrue(
            waitForDeletePreviousFixtureLoaded(for: editCase, in: app, timeout: 3),
            "\(editCase.title) delete-previous fixture did not load. Debug: \(deletePreviousDebug(in: app)) Value: \(editorValue(editor)) Render boxes: \(renderBoxesDebug(in: app))"
        )
        XCTAssertTrue(
            waitForDeletePreviousDebug(containing: "\\n\(deletePreviousTargetLine)", in: app, timeout: 3) != nil,
            "\(editCase.title) delete target was not at a line start before Delete. Debug: \(deletePreviousDebug(in: app))"
        )

        lifecycleActionButton("markdown-action-delete-previous-select-target", in: app).click()
        XCTAssertTrue(
            waitForEditStateDebug(containing: "selection completed applied=true", in: app, timeout: 1),
            "\(editCase.title) delete target selection was not applied. Debug: \(editStateDebug(in: app))"
        )

        clearSystemWarningIfPresent()
        app.activate()
        let beforeDeleteDebug = deletePreviousDebug(in: app)
        app.typeKey(.delete, modifierFlags: [])
        let firstDebug = waitForDeletePreviousDebug(
            containing: deletePreviousTargetLine,
            notContaining: "\\n\(deletePreviousTargetLine)",
            in: app,
            timeout: 3
        )
        let debug: String?
        if let firstDebug {
            debug = firstDebug
        } else {
            if deletePreviousDebug(in: app) == beforeDeleteDebug {
                clearSystemWarningIfPresent()
                app.activate()
                app.typeKey(.delete, modifierFlags: [])
                debug = waitForDeletePreviousDebug(
                    containing: deletePreviousTargetLine,
                    notContaining: "\\n\(deletePreviousTargetLine)",
                    in: app,
                    timeout: 3
                )
            } else {
                debug = nil
            }
        }

        guard let debug else {
            XCTFail("\(editCase.title) Delete at line start did not remove the newline before the target. Debug: \(deletePreviousDebug(in: app)) Selection: \(editStateDebug(in: app))")
            return
        }
        XCTAssertTrue(
            debug.contains(escapedDeletePreviousDebug(editCase.sourceProbe)),
            "\(editCase.title) previous element source disappeared after Delete. Debug: \(debug)"
        )
    }

    private func launchDemo(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"] + extraArguments
        app.launch()
        app.activate()
        return app
    }

    private func demoWindow(in app: XCUIApplication) throws -> XCUIElement {
        let window = app.windows["MarkdownEngine Demo"].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 8), "Demo window did not appear")
        return window
    }

    private func button(for feature: DemoFeature, in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.buttons[feature.identifier]
        if identifierMatch.exists {
            return identifierMatch
        }
        return app.buttons[feature.title]
    }

    private func resetButton(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.buttons["markdown-action-reset"]
        if identifierMatch.exists {
            return identifierMatch
        }
        return app.buttons["Reset"]
    }

    private func characterCountElement(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.descendants(matching: .any)["markdown-demo-character-count"]
        if identifierMatch.waitForExistence(timeout: 1) {
            return identifierMatch
        }
        return app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Characters:")).firstMatch
    }

    private func editStateDebug(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["markdown-demo-edit-state-debug"]
        guard element.exists else { return "<missing>" }
        if let value = element.value as? String, !value.isEmpty {
            return value
        }
        return element.label
    }

    private func renderBoxesDebug(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["markdown-demo-render-box-debug"]
        guard element.exists else { return "<missing>" }
        if let value = element.value as? String, !value.isEmpty {
            return value
        }
        return element.label
    }

    private func deletePreviousDebug(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["markdown-demo-delete-previous-debug"]
        guard element.exists else { return "<missing>" }
        if let value = element.value as? String, !value.isEmpty {
            return value
        }
        return element.label
    }

    private func emptyLineDebug(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["markdown-demo-empty-line-debug"]
        guard element.exists else { return "<missing>" }
        if let value = element.value as? String, !value.isEmpty {
            return value
        }
        return element.label
    }

    private func selectAllDeleteDebug(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["markdown-demo-select-all-delete-debug"]
        guard element.exists else { return "<missing>" }
        if let value = element.value as? String, !value.isEmpty {
            return value
        }
        return element.label
    }

    private func defaultElementEndClickDebug(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["markdown-demo-default-element-end-click-debug"]
        guard element.exists else { return "<missing>" }
        if let value = element.value as? String, !value.isEmpty {
            return value
        }
        return element.label
    }

    private func clearSystemWarningIfPresent() {
        let notificationCenter = XCUIApplication(bundleIdentifier: "com.apple.UserNotificationCenter")
        let warning = notificationCenter.dialogs["警告"].firstMatch
        guard warning.exists else { return }

        let buttonNames = [
            "OK", "Ok", "Close", "Dismiss", "Cancel",
            "确定", "好", "关闭", "取消",
            "action-button-1", "action-button-2", "action-button-3"
        ]
        for name in buttonNames {
            let button = warning.buttons[name].firstMatch
            if button.exists {
                button.click()
                return
            }
        }

        let firstButton = warning.buttons.firstMatch
        if firstButton.exists {
            firstButton.click()
        }
    }

    private func editorElement(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.textViews["markdown-native-text-view"]
        if identifierMatch.waitForExistence(timeout: 1) {
            return identifierMatch
        }
        return app.textViews.firstMatch
    }

    private func editorViewport(in app: XCUIApplication, editor: XCUIElement) -> XCUIElement {
        let scrollViews = app.scrollViews.allElementsBoundByIndex
        if let match = scrollViews.first(where: { scrollView in
            let frame = scrollView.frame
            return frame.width > 0
                && frame.height > 0
                && frame.maxX > editor.frame.minX
                && frame.minX < editor.frame.maxX
                && frame.maxY > editor.frame.minY
                && frame.minY < editor.frame.maxY
        }) {
            return match
        }
        return app.scrollViews.firstMatch
    }

    private func waitForStatus(_ expected: String, in app: XCUIApplication) -> Bool {
        if app.staticTexts[expected].waitForExistence(timeout: 2) {
            return true
        }
        return app.descendants(matching: .any)["markdown-demo-status"].waitForLabel(expected, timeout: 0.5)
    }

    private func waitForEditorValue(containing expected: String, in editor: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if editorValue(editor).contains(expected) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return editorValue(editor).contains(expected)
    }

    private func waitForEditorValue(notContaining unexpected: String, in editor: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if !editorValue(editor).contains(unexpected) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return !editorValue(editor).contains(unexpected)
    }

    private func waitForCharacterCount(_ expected: Int, in element: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if (try? readCharacterCount(from: element)) == expected {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return (try? readCharacterCount(from: element)) == expected
    }

    private func waitForCharacterCountGreaterThan(_ lowerBound: Int, in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let element = characterCountElement(in: app)
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let count = try? readCharacterCount(from: element), count > lowerBound {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return (try? readCharacterCount(from: element)).map { $0 > lowerBound } ?? false
    }

    private func waitForEmptyLineFixtureLoaded(in editor: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let value = editorValue(editor)
            if value.contains("\(emptyLineBeforeLine)\n\n\(emptyLineAfterLine)") {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return editorValue(editor).contains("\(emptyLineBeforeLine)\n\n\(emptyLineAfterLine)")
    }

    private func emptyLineValue(withInsertedText insertedText: String) -> String {
        "\(emptyLineBeforeLine)\n\(insertedText)\n\(emptyLineAfterLine)"
    }

    private func waitForEmptyLineBetweenElementsFixtureLoaded(
        between beforeCase: EditStateCase,
        and afterCase: EditStateCase,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let value = emptyLineDebug(in: app)
            if value.contains(beforeCase.sourceProbe)
                && value.contains(afterCase.sourceProbe)
                && value.contains("\\n\\n") {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        let value = emptyLineDebug(in: app)
        return value.contains(beforeCase.sourceProbe)
            && value.contains(afterCase.sourceProbe)
            && value.contains("\\n\\n")
    }

    private func emptyLineDebug(
        _ debug: String,
        contains insertedText: String,
        between beforeCase: EditStateCase,
        and afterCase: EditStateCase
    ) -> Bool {
        let nsDebug = debug as NSString
        let beforeRange = nsDebug.range(of: beforeCase.sourceProbe)
        let insertedRange = nsDebug.range(of: insertedText)
        guard beforeRange.location != NSNotFound,
              insertedRange.location != NSNotFound,
              beforeRange.location < insertedRange.location else {
            return false
        }
        let afterSearchRange = NSRange(
            location: NSMaxRange(insertedRange),
            length: max(0, nsDebug.length - NSMaxRange(insertedRange))
        )
        let afterRange = nsDebug.range(of: afterCase.sourceProbe, options: [], range: afterSearchRange)
        return afterRange.location != NSNotFound
            && debug.contains("\\n\(insertedText)\\n")
    }

    private func editStateCase(identifier: String) throws -> EditStateCase {
        try XCTUnwrap(
            editStateCases.first { $0.identifier == identifier },
            "Missing edit-state case \(identifier)"
        )
    }

    private func emptyLineBetweenElementsArguments(for combination: EmptyLineBetweenElementCombination) -> [String] {
        [
            "--ui-testing-empty-line-between-elements-input",
            "--ui-testing-empty-line-between-elements-before=\(combination.beforeIdentifier)",
            "--ui-testing-empty-line-between-elements-after=\(combination.afterIdentifier)"
        ]
    }

    private func exposeSource(for editCase: EditStateCase, in app: XCUIApplication, editor: XCUIElement) -> Bool {
        if let box = waitForRenderBox(for: editCase, in: app, timeout: 2) {
            click(box, in: editor)
            if waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1.2) {
                return true
            }
        }
        for offset in editCase.activationOffsets + EditStateCase.defaultActivationOffsets {
            editor.coordinate(withNormalizedOffset: offset).click()
            if waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 0.8) {
                return true
            }
        }
        return sourceIsVisible(for: editCase, in: app, editor: editor)
    }

    private func ensureSourceVisible(for editCase: EditStateCase, in app: XCUIApplication, editor: XCUIElement) -> Bool {
        if sourceIsVisible(for: editCase, in: app, editor: editor) {
            return true
        }
        return exposeSource(for: editCase, in: app, editor: editor)
    }

    private func resetEditStateFixture(for editCase: EditStateCase, in app: XCUIApplication, editor: XCUIElement) -> Bool {
        resetButton(in: app).click()
        guard waitForFixtureLoaded(for: editCase, in: app, editor: editor, timeout: 2) else {
            return false
        }
        if let hiddenSourceProbe = editCase.hiddenSourceProbe {
            return waitForEditorValue(notContaining: hiddenSourceProbe, in: editor, timeout: 2)
        }
        return true
    }

    private func waitForFixtureLoaded(
        for editCase: EditStateCase,
        in app: XCUIApplication,
        editor: XCUIElement,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if fixtureIsLoaded(for: editCase, in: app, editor: editor) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return fixtureIsLoaded(for: editCase, in: app, editor: editor)
    }

    private func waitForDeletePreviousFixtureLoaded(
        for editCase: EditStateCase,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if deletePreviousFixtureIsLoaded(for: editCase, in: app) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return deletePreviousFixtureIsLoaded(for: editCase, in: app)
    }

    private func deletePreviousFixtureIsLoaded(for editCase: EditStateCase, in app: XCUIApplication) -> Bool {
        let debug = deletePreviousDebug(in: app)
        return debug.contains("Before delete previous")
            && debug.contains(deletePreviousTargetLine)
            && debug.contains("After delete previous")
            && debug.contains(escapedDeletePreviousDebug(editCase.sourceProbe))
    }

    private func fixtureIsLoaded(for editCase: EditStateCase, in app: XCUIApplication, editor: XCUIElement) -> Bool {
        if editorValue(editor).contains(editCase.renderedProbe) {
            return true
        }
        let boxes = parseRenderBoxes(from: renderBoxesDebug(in: app))
        return boxes.contains { box in
            box.matches(editCase) || box.kind == editCase.debugKind
        }
    }

    private func pasteLifecycleText(
        _ text: String,
        marker: String,
        editCase: EditStateCase,
        in app: XCUIApplication,
        editor: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            ensureSourceVisible(for: editCase, in: app, editor: editor),
            "\(editCase.title) source edit state was not visible before inserting \(marker). Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
        pasteText(text, in: app, focusedElement: editor, file: file, line: line)
        if !waitForEditorValue(containing: marker, in: editor, timeout: 1) {
            _ = ensureSourceVisible(for: editCase, in: app, editor: editor)
            if let activeBox = waitForRenderBox(for: editCase, in: app, timeout: 0.5, activeOnly: true) {
                click(activeBox, in: editor)
                _ = waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 0.5)
            }
            pasteText(text, in: app, focusedElement: editor, file: file, line: line)
        }
        XCTAssertTrue(
            waitForEditorValue(containing: marker, in: editor, timeout: 3),
            "\(editCase.title) did not accept \(marker) while in edit state. Value: \(editorValue(editor)) Debug: \(editStateDebug(in: app)) Render boxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
    }

    private func exitSource(
        for editCase: EditStateCase,
        in app: XCUIApplication,
        editor: XCUIElement,
        expectsOriginalSourceHidden: Bool = false
    ) -> Bool {
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.86)).click()
        guard waitForSourceInactive(for: editCase, in: app, timeout: 2) else {
            return false
        }
        if expectsOriginalSourceHidden,
           let hiddenSourceProbe = editCase.hiddenSourceProbe {
            return waitForEditorValue(notContaining: hiddenSourceProbe, in: editor, timeout: 2)
        }
        return true
    }

    private func waitForSourceInactive(
        for editCase: EditStateCase,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if waitForRenderBox(for: editCase, in: app, timeout: 0.05, activeOnly: true) == nil {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return waitForRenderBox(for: editCase, in: app, timeout: 0.05, activeOnly: true) == nil
    }

    private func waitForSourceVisible(
        for editCase: EditStateCase,
        in app: XCUIApplication,
        editor: XCUIElement,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if sourceIsVisible(for: editCase, in: app, editor: editor) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return sourceIsVisible(for: editCase, in: app, editor: editor)
    }

    private func sourceIsVisible(for editCase: EditStateCase, in app: XCUIApplication, editor: XCUIElement) -> Bool {
        let value = editorValue(editor)
        if value.contains(editCase.sourceProbe) {
            return true
        }
        if let hiddenSourceProbe = editCase.hiddenSourceProbe {
            if value.contains(hiddenSourceProbe) {
                return true
            }
        }
        switch editCase.identifier {
        case "blockquote":
            return value.contains("> ")
        case "unorderedList":
            return value.contains("+ ") || value.contains("- ") || value.contains("* ")
        case "orderedList":
            return value.range(of: #"(^|\n)\d+\. "#, options: .regularExpression) != nil
        case "taskList":
            return value.contains("- [ ]") || value.contains("- [x]")
        case "table":
            return value.contains("|")
        case "image":
            return value.contains("![")
        case "horizontalRule":
            return value.contains("---") || value.contains("***") || value.contains("___")
        case "codeBlock":
            return value.contains("```")
        case "mermaid":
            return value.contains("```mermaid") || value.contains("```")
        default:
            break
        }
        return false
    }

    private func clickRenderedBox(for editCase: EditStateCase, in app: XCUIApplication, editor: XCUIElement) {
        if let box = waitForRenderBox(for: editCase, in: app, timeout: 1) {
            click(box, in: editor)
        } else {
            editCase.clickMoveOffset.coordinate(in: editor).click()
        }
    }

    private func click(_ box: RenderElementBox, in editor: XCUIElement) {
        let frame = editor.frame
        let rawX: CGFloat
        if box.isBlockElement {
            rawX = box.rect.minX + min(48, max(28, box.rect.width * 0.08))
        } else {
            rawX = box.rect.midX
        }
        let rawY = box.rect.midY
        let maxX = frame.width > 8 ? frame.width - 4 : rawX
        let maxY = frame.height > 8 ? frame.height - 4 : rawY
        let x = min(max(rawX, 4), max(4, maxX))
        let y = min(max(rawY, 4), max(4, maxY))
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: x, dy: y))
            .click()
    }

    private func clickEnd(_ box: RenderElementBox, in editor: XCUIElement, viewport: XCUIElement, window: XCUIElement) {
        let visualRect = box.textRect.isUsable ? box.textRect : box.rect
        clickEditorPoint(
            CGPoint(x: box.rect.maxX + 20, y: visualRect.midY),
            in: editor,
            viewport: viewport,
            window: window
        )
    }

    private func clickEditorPoint(_ point: CGPoint, in editor: XCUIElement, viewport: XCUIElement, window: XCUIElement) {
        guard point.x.isFinite,
              point.y.isFinite,
              point.x >= 0,
              point.y >= 0 else {
            XCTFail(
                "Editor click point is invalid. point=\(point) editorFrame=\(editor.frame) viewportFrame=\(viewport.frame) windowFrame=\(window.frame)"
            )
            return
        }
        let clampedPoint = CGPoint(
            x: min(max(point.x, 4), max(4, min(editor.frame.width - 4, viewport.frame.width - 24))),
            y: max(point.y, 4)
        )
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: clampedPoint.x, dy: clampedPoint.y))
            .click()
    }

    private func waitForRenderBox(
        for editCase: EditStateCase,
        in app: XCUIApplication,
        timeout: TimeInterval,
        activeOnly: Bool = false
    ) -> RenderElementBox? {
        let element = app.descendants(matching: .any)["markdown-demo-render-box-debug"]
        guard element.waitForExistence(timeout: min(2, max(0.05, timeout))) else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let boxes = parseRenderBoxes(from: renderBoxesDebug(in: app))
            if activeOnly {
                if let activeMatch = boxes.first(where: { $0.matches(editCase) && $0.active }) {
                    return activeMatch
                }
                if let activeKindMatch = boxes.first(where: { $0.kind == editCase.debugKind && $0.active }) {
                    return activeKindMatch
                }
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
                continue
            }
            if let match = boxes.first(where: { $0.matches(editCase) }) {
                return match
            }
            if let activeMatch = boxes.first(where: { $0.kind == editCase.debugKind && $0.active }) {
                return activeMatch
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        let boxes = parseRenderBoxes(from: renderBoxesDebug(in: app))
        if activeOnly {
            return boxes.first(where: { $0.matches(editCase) && $0.active })
                ?? boxes.first(where: { $0.kind == editCase.debugKind && $0.active })
        }
        return boxes.first(where: { $0.matches(editCase) })
            ?? boxes.first(where: { $0.kind == editCase.debugKind && $0.active })
            ?? boxes.first(where: { $0.kind == editCase.debugKind })
    }

    private func waitForDefaultDocumentRenderBox(
        for elementCase: DefaultElementEndClickCase,
        in app: XCUIApplication,
        timeout: TimeInterval,
        activeOnly: Bool = false
    ) -> RenderElementBox? {
        let element = app.descendants(matching: .any)["markdown-demo-render-box-debug"]
        guard element.waitForExistence(timeout: min(2, max(0.05, timeout))) else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let boxes = parseRenderBoxes(from: renderBoxesDebug(in: app))
            if let match = boxes.first(where: { $0.matches(elementCase) && (!activeOnly || $0.active) }) {
                return match
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        let boxes = parseRenderBoxes(from: renderBoxesDebug(in: app))
        return boxes.first(where: { $0.matches(elementCase) && (!activeOnly || $0.active) })
    }

    private func parseRenderBoxes(from rawValue: String) -> [RenderElementBox] {
        rawValue
            .split(separator: "\n")
            .compactMap { line -> RenderElementBox? in
                guard line.contains("kind="), line.contains("box=") else { return nil }
                var fields: [String: String] = [:]
                for part in line.split(separator: ";") {
                    guard let equalsIndex = part.firstIndex(of: "=") else { continue }
                    let key = String(part[..<equalsIndex])
                    let value = String(part[part.index(after: equalsIndex)...])
                    fields[key] = value
                }
                guard let kind = fields["kind"],
                      let boxValue = fields["box"] else {
                    return nil
                }
                let values = boxValue
                    .split(separator: ",")
                    .compactMap { Double($0) }
                guard values.count == 4 else { return nil }
                return RenderElementBox(
                    kind: kind,
                    active: fields["active"] == "1",
                    source: fields["source"] ?? "",
                    display: fields["display"] ?? "",
                    displayRange: parseRange(fields["displayRange"]),
                    storageRange: parseRange(fields["storageRange"]),
                    textRect: parseRect(fields["textBox"]),
                    rect: CGRect(
                        x: CGFloat(values[0]),
                        y: CGFloat(values[1]),
                        width: CGFloat(values[2]),
                        height: CGFloat(values[3])
                    )
                )
            }
    }

    private func parseRange(_ rawValue: String?) -> NSRange {
        guard let rawValue else { return NSRange(location: 0, length: 0) }
        let parts = rawValue.split(separator: ",").compactMap { Int($0) }
        guard parts.count == 2 else { return NSRange(location: 0, length: 0) }
        return NSRange(location: parts[0], length: parts[1])
    }

    private func parseRect(_ rawValue: String?) -> CGRect {
        guard let rawValue else { return .zero }
        let values = rawValue.split(separator: ",").compactMap { Double($0) }
        guard values.count == 4 else { return .zero }
        return CGRect(
            x: CGFloat(values[0]),
            y: CGFloat(values[1]),
            width: CGFloat(values[2]),
            height: CGFloat(values[3])
        )
    }

    private func lifecycleActionButton(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 2), "Missing lifecycle action button \(identifier)")
        return button
    }

    private func waitForEditStateDebug(containing marker: String, in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if editStateDebug(in: app).contains(marker) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return editStateDebug(in: app).contains(marker)
    }

    private func waitForDeletePreviousDebug(
        containing expected: String,
        notContaining unexpected: String? = nil,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) -> String? {
        let element = app.descendants(matching: .any)["markdown-demo-delete-previous-debug"]
        guard element.waitForExistence(timeout: min(2, max(0.05, timeout))) else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        var lastValue = deletePreviousDebug(in: app)
        repeat {
            lastValue = deletePreviousDebug(in: app)
            if lastValue.contains(expected),
               unexpected.map({ !lastValue.contains($0) }) ?? true {
                return lastValue
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        lastValue = deletePreviousDebug(in: app)
        if lastValue.contains(expected),
           unexpected.map({ !lastValue.contains($0) }) ?? true {
            return lastValue
        }
        return nil
    }

    private func waitForEmptyLineDebug(
        containing expected: String,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) -> String? {
        let element = app.descendants(matching: .any)["markdown-demo-empty-line-debug"]
        guard element.waitForExistence(timeout: min(2, max(0.05, timeout))) else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        var lastValue = emptyLineDebug(in: app)
        repeat {
            lastValue = emptyLineDebug(in: app)
            if lastValue.contains(expected) {
                return lastValue
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        lastValue = emptyLineDebug(in: app)
        if lastValue.contains(expected) {
            return lastValue
        }
        return nil
    }

    private func waitForDefaultElementEndClickDebug(
        containing expected: String,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) -> String? {
        let element = app.descendants(matching: .any)["markdown-demo-default-element-end-click-debug"]
        guard element.waitForExistence(timeout: min(2, max(0.05, timeout))) else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        var lastValue = defaultElementEndClickDebug(in: app)
        repeat {
            lastValue = defaultElementEndClickDebug(in: app)
            if lastValue.contains(expected) {
                return lastValue
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        lastValue = defaultElementEndClickDebug(in: app)
        if lastValue.contains(expected) {
            return lastValue
        }
        return nil
    }

    private func waitForMarkedTextCompletion(in app: XCUIApplication, timeout: TimeInterval) throws -> String {
        let deadline = Date().addingTimeInterval(timeout)
        var lastValue = editStateDebug(in: app)
        repeat {
            lastValue = editStateDebug(in: app)
            if lastValue.contains("marked completed applied=true") {
                return lastValue
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        XCTFail("Marked-text simulation did not complete. Last debug: \(lastValue)")
        return lastValue
    }

    private func lifecyclePair(named name: String, in rawValue: String) -> (location: Int, length: Int)? {
        guard let range = rawValue.range(of: "\(name)=") else { return nil }
        let token = rawValue[range.upperBound...].split(separator: " ").first.map(String.init) ?? ""
        let parts = token.split(separator: ",").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return (parts[0], parts[1])
    }

    private func escapedDebugText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    private func escapedDeletePreviousDebug(_ value: String) -> String {
        escapedDebugText(value)
    }

    private func editorValue(_ editor: XCUIElement) -> String {
        if let value = editor.value as? String {
            return value
        }
        return editor.label
    }

    private func pasteText(
        _ text: String,
        in app: XCUIApplication,
        focusedElement: XCUIElement? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let pasteboard = NSPasteboard.general
        pasteboard.declareTypes([.string], owner: nil)
        XCTAssertTrue(
            pasteboard.setString(text, forType: .string),
            "Could not write UI test text to pasteboard",
            file: file,
            line: line
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        if let focusedElement {
            focusedElement.typeKey("v", modifierFlags: .command)
        } else {
            app.typeKey("v", modifierFlags: .command)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }

    private func waitForCaretCenteringDelta(
        reason expectedReason: String,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) throws -> Double {
        let element = app.descendants(matching: .any)["markdown-demo-caret-centering-debug"]
        XCTAssertTrue(element.waitForExistence(timeout: 2), "Caret centering debug label is missing")

        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
            if raw.contains("reason=\(expectedReason)"),
               let delta = caretCenteringDelta(from: raw) {
                return delta
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
        XCTFail("Caret centering debug did not reach reason=\(expectedReason). Last value: \(raw)")
        return .infinity
    }

    private func caretCenteringDelta(from rawValue: String) -> Double? {
        guard let deltaPart = rawValue.components(separatedBy: "delta=").dropFirst().first else {
            return nil
        }
        let token = deltaPart.split(separator: " ").first.map(String.init) ?? ""
        return Double(token)
    }

    private func readCharacterCount(from element: XCUIElement) throws -> Int {
        XCTAssertTrue(element.waitForExistence(timeout: 2), "Character count label is missing")
        let rawText = element.label.isEmpty ? (element.value as? String ?? "") : element.label
        let digits = rawText.filter(\.isNumber)
        guard let count = Int(digits) else {
            XCTFail("Could not parse character count from '\(rawText)'")
            return 0
        }
        return count
    }

    private func assertScreenshotHasVisibleContent(
        _ screenshot: XCUIScreenshot,
        context: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let data = screenshot.pngRepresentation
        XCTAssertGreaterThan(data.count, 24_000, "Screenshot for \(context) is unexpectedly small", file: file, line: line)

        guard
            let image = NSImage(data: data),
            let tiffData = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiffData)
        else {
            XCTFail("Could not decode screenshot for \(context)", file: file, line: line)
            return
        }

        let xStep = max(1, bitmap.pixelsWide / 80)
        let yStep = max(1, bitmap.pixelsHigh / 80)
        var sampledPixels = 0
        var nonBlankPixels = 0
        var colorBuckets = Set<Int>()

        for y in stride(from: 0, to: bitmap.pixelsHigh, by: yStep) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: xStep) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else {
                    continue
                }
                sampledPixels += 1
                let red = color.redComponent
                let green = color.greenComponent
                let blue = color.blueComponent
                let alpha = color.alphaComponent
                let brightness = (red + green + blue) / 3.0
                if alpha > 0.1 && brightness < 0.96 {
                    nonBlankPixels += 1
                }
                let bucket = (Int(red * 5) << 8) | (Int(green * 5) << 4) | Int(blue * 5)
                colorBuckets.insert(bucket)
            }
        }

        XCTAssertGreaterThan(sampledPixels, 100, "Screenshot for \(context) has too few sampled pixels", file: file, line: line)
        XCTAssertGreaterThan(nonBlankPixels, 50, "Screenshot for \(context) appears blank", file: file, line: line)
        XCTAssertGreaterThan(colorBuckets.count, 4, "Screenshot for \(context) has too little visual variation", file: file, line: line)
    }

}

private struct DemoFeature {
    let identifier: String
    let title: String
}

private struct RepresentativeMarkdownFixture {
    let identifier: String
    let visibleProbe: String
}

private struct EmptyLineBetweenElementCombination {
    let beforeIdentifier: String
    let afterIdentifier: String
}

private struct DefaultElementEndClickCase {
    static let marker = "default end click"

    let identifier: String
    let title: String
    let kind: String
    let source: String
    let sourceProbe: String
    let inactiveExpectedTextAfterMarker: String
    let activeExpectedTextAfterMarker: String
    let inactiveExpectedVisibleTextAfterMarker: String
    let activeExpectedVisibleTextAfterMarker: String
    let displayProbe: String?

    init(
        identifier: String,
        title: String,
        kind: String,
        source: String,
        sourceProbe: String? = nil,
        inactiveExpectedTextAfterMarker: String? = nil,
        activeExpectedTextAfterMarker: String? = nil,
        inactiveExpectedVisibleTextAfterMarker: String? = nil,
        activeExpectedVisibleTextAfterMarker: String? = nil,
        displayProbe: String?
    ) {
        self.identifier = identifier
        self.title = title
        self.kind = kind
        self.source = source
        self.sourceProbe = sourceProbe ?? source
        self.inactiveExpectedTextAfterMarker = inactiveExpectedTextAfterMarker ?? source + Self.marker
        self.activeExpectedTextAfterMarker = activeExpectedTextAfterMarker ?? source + Self.marker
        self.inactiveExpectedVisibleTextAfterMarker = inactiveExpectedVisibleTextAfterMarker ?? self.inactiveExpectedTextAfterMarker
        self.activeExpectedVisibleTextAfterMarker = activeExpectedVisibleTextAfterMarker ?? self.activeExpectedTextAfterMarker
        self.displayProbe = displayProbe
    }

    func expectedTextAfterMarker(initiallyActive: Bool) -> String {
        initiallyActive ? activeExpectedTextAfterMarker : inactiveExpectedTextAfterMarker
    }

    func expectedVisibleTextAfterMarker(initiallyActive: Bool) -> String {
        initiallyActive ? activeExpectedVisibleTextAfterMarker : inactiveExpectedVisibleTextAfterMarker
    }
}

private struct EditStateCase {
    static let defaultActivationOffsets = [
        CGVector(dx: 0.06, dy: 0.14),
        CGVector(dx: 0.12, dy: 0.14),
        CGVector(dx: 0.24, dy: 0.14),
        CGVector(dx: 0.36, dy: 0.15),
        CGVector(dx: 0.50, dy: 0.16),
        CGVector(dx: 0.08, dy: 0.20),
        CGVector(dx: 0.24, dy: 0.20),
        CGVector(dx: 0.42, dy: 0.24)
    ]

    let identifier: String
    let title: String
    let renderedProbe: String
    let sourceProbe: String
    let hiddenSourceProbe: String?
    let activationOffsets: [CGVector]
    let keyboardMoveKey: XCUIKeyboardKey

    init(
        identifier: String,
        title: String,
        renderedProbe: String,
        sourceProbe: String,
        hiddenSourceProbe: String?,
        activationOffsets: [CGVector] = [],
        keyboardMoveKey: XCUIKeyboardKey = XCUIKeyboardKey.leftArrow
    ) {
        self.identifier = identifier
        self.title = title
        self.renderedProbe = renderedProbe
        self.sourceProbe = sourceProbe
        self.hiddenSourceProbe = hiddenSourceProbe
        self.activationOffsets = activationOffsets
        self.keyboardMoveKey = keyboardMoveKey
    }

    var clickMoveOffset: CGVector {
        activationOffsets.first ?? Self.defaultActivationOffsets[1]
    }

    var debugKind: String {
        switch identifier {
        case "heading1": return "heading1"
        case "heading2": return "heading2"
        case "bold": return "bold"
        case "italic": return "italic"
        case "strikethrough": return "strikethrough"
        case "link": return "link"
        case "wikiLink": return "wikiLink"
        case "inlineCode": return "inlineCode"
        case "codeBlock": return "codeBlock"
        case "blockquote": return "blockQuote"
        case "unorderedList": return "unorderedListItem"
        case "orderedList": return "orderedListItem"
        case "taskList": return "taskListItem"
        case "table": return "table"
        case "image": return "image"
        case "horizontalRule": return "horizontalRule"
        case "mermaid": return "mermaid"
        default: return identifier
        }
    }
}

private struct RenderElementBox {
    let kind: String
    let active: Bool
    let source: String
    let display: String
    let displayRange: NSRange
    let storageRange: NSRange
    let textRect: CGRect
    let rect: CGRect

    func matches(_ editCase: EditStateCase) -> Bool {
        kind == editCase.debugKind
            && (
                source.contains(editCase.sourceProbe)
                    || display.contains(editCase.renderedProbe)
                    || source.contains(editCase.renderedProbe)
            )
    }

    func matches(_ elementCase: DefaultElementEndClickCase) -> Bool {
        kind == elementCase.kind
            && source.contains(elementCase.sourceProbe)
            && (elementCase.displayProbe.map { display.contains($0) || source.contains($0) } ?? true)
    }

    var isBlockElement: Bool {
        switch kind {
        case "heading1", "heading2", "heading3", "heading4", "heading5", "heading6",
             "codeBlock", "blockQuote", "unorderedListItem", "orderedListItem", "taskListItem",
             "table", "image", "horizontalRule", "mermaid":
            return true
        default:
            return false
        }
    }
}

private extension CGVector {
    func coordinate(in element: XCUIElement) -> XCUICoordinate {
        element.coordinate(withNormalizedOffset: self)
    }
}

private extension CGRect {
    var isUsable: Bool {
        isNull == false
            && isInfinite == false
            && origin.x.isFinite
            && origin.y.isFinite
            && width.isFinite
            && height.isFinite
            && width > 0
            && height > 0
    }
}

private extension XCUIElement {
    func waitForLabel(_ expectedLabel: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if label == expectedLabel {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return label == expectedLabel
    }
}
