import UIKit
import XCTest

final class MarkdownEngineDemoIOSUITests: XCTestCase {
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
                CGVector(dx: 0.08, dy: 0.26),
                CGVector(dx: 0.18, dy: 0.28),
                CGVector(dx: 0.28, dy: 0.32),
                CGVector(dx: 0.12, dy: 0.38)
            ]
        ),
        EditStateCase(identifier: "bold", title: "Bold", renderedProbe: "Lifecycle bold", sourceProbe: "**Lifecycle bold**", hiddenSourceProbe: "**"),
        EditStateCase(identifier: "italic", title: "Italic", renderedProbe: "Lifecycle italic", sourceProbe: "*Lifecycle italic*", hiddenSourceProbe: "*"),
        EditStateCase(identifier: "strikethrough", title: "Strikethrough", renderedProbe: "Lifecycle strikethrough", sourceProbe: "~~Lifecycle strikethrough~~", hiddenSourceProbe: "~~"),
        EditStateCase(identifier: "link", title: "Link", renderedProbe: "Lifecycle link", sourceProbe: "[Lifecycle link](https://example.com/lifecycle)", hiddenSourceProbe: "https://example.com/lifecycle"),
        EditStateCase(identifier: "wikiLink", title: "Wiki Link", renderedProbe: "Lifecycle Wiki", sourceProbe: "[[lifecycle-wiki|Lifecycle Wiki]]", hiddenSourceProbe: "[["),
        EditStateCase(identifier: "inlineCode", title: "Inline Code", renderedProbe: "lifecycleCode()", sourceProbe: "`lifecycleCode()`", hiddenSourceProbe: "`"),
        EditStateCase(identifier: "codeBlock", title: "Code Block", renderedProbe: "let lifecycle", sourceProbe: "```swift", hiddenSourceProbe: "```swift", activationOffsets: [CGVector(dx: 0.28, dy: 0.16), CGVector(dx: 0.45, dy: 0.20)]),
        EditStateCase(identifier: "blockquote", title: "Blockquote", renderedProbe: "Lifecycle blockquote", sourceProbe: "> Lifecycle blockquote", hiddenSourceProbe: "> Lifecycle blockquote"),
        EditStateCase(identifier: "unorderedList", title: "Unordered List", renderedProbe: "Lifecycle unordered", sourceProbe: "+ Lifecycle unordered", hiddenSourceProbe: "+ Lifecycle unordered"),
        EditStateCase(identifier: "orderedList", title: "Ordered List", renderedProbe: "Lifecycle ordered second", sourceProbe: "1. Lifecycle ordered second", hiddenSourceProbe: "1. Lifecycle ordered second", activationOffsets: [CGVector(dx: 0.28, dy: 0.18), CGVector(dx: 0.45, dy: 0.21)]),
        EditStateCase(identifier: "taskList", title: "Task List", renderedProbe: "Lifecycle task", sourceProbe: "- [ ] Lifecycle task", hiddenSourceProbe: "- [ ] Lifecycle task"),
        EditStateCase(identifier: "table", title: "Table", renderedProbe: "Option", sourceProbe: "| Option | Value |", hiddenSourceProbe: "| ", activationOffsets: [CGVector(dx: 0.22, dy: 0.15), CGVector(dx: 0.46, dy: 0.18), CGVector(dx: 0.34, dy: 0.22)]),
        EditStateCase(identifier: "image", title: "Image", renderedProbe: "Lifecycle image", sourceProbe: "![Lifecycle image]", hiddenSourceProbe: "![", activationOffsets: [CGVector(dx: 0.34, dy: 0.20), CGVector(dx: 0.50, dy: 0.25)]),
        EditStateCase(identifier: "horizontalRule", title: "Horizontal Rule", renderedProbe: "Before edit lifecycle", sourceProbe: "---", hiddenSourceProbe: "---", activationOffsets: [CGVector(dx: 0.45, dy: 0.14), CGVector(dx: 0.25, dy: 0.17)], keyboardMoveKey: XCUIKeyboardKey.rightArrow),
        EditStateCase(identifier: "mermaid", title: "Mermaid", renderedProbe: "Lifecycle", sourceProbe: "```mermaid", hiddenSourceProbe: "```mermaid", activationOffsets: [CGVector(dx: 0.30, dy: 0.16), CGVector(dx: 0.48, dy: 0.21)])
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testDemoRendersMarkdownTagsInMemoryScreenshot() throws {
        let app = launchDemo()
        _ = try demoRoot(in: app)

        XCTAssertTrue(app.staticTexts["MarkdownEngine Demo"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Tags"].waitForExistence(timeout: 2))
        XCTAssertTrue(tagPalette(in: app).waitForExistence(timeout: 2))
        XCTAssertTrue(editorElement(in: app).waitForExistence(timeout: 2))

        for feature in features {
            XCTAssertTrue(
                button(for: feature, in: app).waitForExistence(timeout: 2),
                "Missing demo control for \(feature.title)"
            )
        }

        let screenshot = XCUIScreen.main.screenshot()
        try assertScreenshotHasVisibleContent(screenshot, context: "initial markdown demo")
    }

    func testTagButtonsUpdateEditorAndScreenshotsWithoutPersistingImages() throws {
        let app = launchDemo()
        _ = try demoRoot(in: app)
        let characterCount = characterCountElement(in: app)
        var previousCount = try readCharacterCount(from: characterCount)
        var previousScreenshot = XCUIScreen.main.screenshot().pngRepresentation

        for feature in features {
            let button = button(for: feature, in: app)
            XCTAssertTrue(makeElementHittable(button, in: app), "Missing hittable \(feature.title) button")
            button.tap()

            XCTAssertTrue(
                waitForStatus("Inserted \(feature.title)", in: app),
                "Status did not update after tapping \(feature.title)"
            )

            let nextCount = try readCharacterCount(from: characterCount)
            XCTAssertGreaterThan(nextCount, previousCount, "\(feature.title) did not append markdown")
            previousCount = nextCount

            if feature.identifier == "markdown-tag-image" {
                XCTAssertTrue(
                    waitForImageURL(containing: "https://octodex.github.com/images/dojocat.jpg", in: app),
                    "Image provider did not observe inserted image URL"
                )
            }

            if shouldCaptureTagScreenshot(for: feature) {
                let screenshot = XCUIScreen.main.screenshot()
                try assertScreenshotHasVisibleContent(screenshot, context: feature.title)
                XCTAssertNotEqual(
                    screenshot.pngRepresentation,
                    previousScreenshot,
                    "Screenshot did not change after tapping \(feature.title)"
                )
                previousScreenshot = screenshot.pngRepresentation
            }
        }
    }

    private func shouldCaptureTagScreenshot(for feature: DemoFeature) -> Bool {
        switch feature.identifier {
        case "markdown-tag-horizontalRule", "markdown-tag-mermaid":
            return false
        default:
            return true
        }
    }

    func testResetRestoresTheDemoDocument() throws {
        let app = launchDemo()
        _ = try demoRoot(in: app)
        let characterCount = characterCountElement(in: app)
        let initialCount = try readCharacterCount(from: characterCount)

        let tableButton = button(for: DemoFeature(identifier: "markdown-tag-table", title: "Table"), in: app)
        XCTAssertTrue(makeElementHittable(tableButton, in: app), "Table button was not hittable")
        tableButton.tap()
        XCTAssertTrue(waitForStatus("Inserted Table", in: app))
        XCTAssertGreaterThan(try readCharacterCount(from: characterCount), initialCount)

        resetButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Ready", in: app))
        XCTAssertEqual(try readCharacterCount(from: characterCount), initialCount)
    }

    func testTableToolbarResizesTheActiveTable() throws {
        try runTableToolbarResizeScenario()
    }

    func testLoadsRepresentativeSampleFixtures() throws {
        for fixture in representativeSampleFixtures {
            let app = launchDemo(extraArguments: ["--ui-testing-sample-fixture=\(fixture.identifier)"])

            _ = try demoRoot(in: app)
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

        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForFixtureLoaded(for: editCase, in: app, editor: editor, timeout: 3),
            "Table fixture did not load. Value: \(editorValue(editor)); renderBoxes: \(renderBoxesDebug(in: app))"
        )
        let initialCount = try readCharacterCount(from: characterCountElement(in: app))
        clickRenderedBox(for: editCase, in: app, editor: editor)
        XCTAssertTrue(
            waitForEditorValue(notContaining: "|", in: editor, timeout: 1),
            "Table click exposed raw source instead of keeping rendered table state. Value: \(editorValue(editor)); renderBoxes: \(renderBoxesDebug(in: app))"
        )
        let toolbar = app.descendants(matching: .any)["markdown-table-toolbar"]
        XCTAssertTrue(toolbar.waitForExistence(timeout: 3), "Table toolbar is missing")
        XCTAssertFalse(
            app.descendants(matching: .any)["markdown-table-toolbar-scroll-left"].exists,
            "iOS table toolbar should not show a left scroll button"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["markdown-table-toolbar-scroll-right"].exists,
            "iOS table toolbar should not show a right scroll button"
        )

        let sizeControls = app.descendants(matching: .any)["markdown-table-size-controls"]
        XCTAssertTrue(sizeControls.waitForExistence(timeout: 3), "Size Controls toolbar button is missing")
        sizeControls.tap()
        let sizeToolbar = app.descendants(matching: .any)["markdown-table-size-toolbar"]
        XCTAssertTrue(sizeToolbar.waitForExistence(timeout: 3), "Size toolbar row is missing")

        let addColumn = app.descendants(matching: .any)["markdown-table-add-column"]
        XCTAssertTrue(addColumn.waitForExistence(timeout: 3), "Add Column toolbar button is missing")
        addColumn.tap()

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

        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForFixtureLoaded(for: editCase, in: app, editor: editor, timeout: 3),
            "Table fixture did not load. Value: \(editorValue(editor)); renderBoxes: \(renderBoxesDebug(in: app))"
        )
        clickRenderedBox(for: editCase, in: app, editor: editor)
        XCTAssertTrue(
            waitForEditorValue(notContaining: "|", in: editor, timeout: 1),
            "Table tap exposed raw source before Show Source. Value: \(editorValue(editor))"
        )

        let showSource = app.descendants(matching: .any)["markdown-table-show-source"]
        XCTAssertTrue(showSource.waitForExistence(timeout: 3), "Show Source toolbar button is missing")
        showSource.tap()

        XCTAssertTrue(
            waitForEditorValue(containing: editCase.sourceProbe, in: editor, timeout: 3),
            "Show Source did not expose table markdown. Value: \(editorValue(editor))"
        )
    }

    func testClickingInactiveCodeBlockOpensSourceEditingAtClickedBlock() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-code-block-click"])
        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")

        XCTAssertTrue(
            waitForEditorValue(containing: "let sample", in: editor, timeout: 2),
            "Code block fixture did not load"
        )
        XCTAssertFalse(editorValue(editor).contains("```swift"), "Inactive WYSIWYG code block should hide fences before tap")

        let beforeTap = XCUIScreen.main.screenshot()
        try assertScreenshotHasVisibleContent(beforeTap, context: "code block before tap")

        var exposedSource = false
        for verticalOffset in [0.055, 0.075, 0.095, 0.115, 0.14, 0.18] {
            editor.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: verticalOffset)).tap()
            if waitForEditorValue(containing: "```swift", in: editor, timeout: 1) {
                exposedSource = true
                break
            }
        }
        XCTAssertTrue(exposedSource, "Tapping inactive code block did not expose source fences")

        let afterTap = XCUIScreen.main.screenshot()
        try assertScreenshotHasVisibleContent(afterTap, context: "code block after tap")

        let debug = try waitForEditorDebug(reason: "codeBlockActivation-finalFocus", in: app, timeout: 2)
        let selectionLocation = try parseSelectionLocation(from: debug)

        let value = editorValue(editor) as NSString
        let openingFence = value.range(of: "```swift")
        XCTAssertNotEqual(openingFence.location, NSNotFound)
        guard openingFence.location != NSNotFound else {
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
        XCTAssertGreaterThan(selectionLocation, openingFence.location)
        XCTAssertLessThan(selectionLocation, closingFence.location)
        XCTAssertLessThan(selectionLocation, afterText.location)
    }

    func testDefaultEditorUsesTextKit2RuntimeLayoutBridge() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-keyboard-navigation"])
        _ = try demoRoot(in: app)
        XCTAssertTrue(editorElement(in: app).waitForExistence(timeout: 4), "Editor text view is missing")

        focusDoneTaskButton(in: app).tap()

        let debug = try waitForEditorDebug(reason: "setSelectionRequest", in: app, timeout: 3)
        XCTAssertTrue(debug.contains("textKit2=true"), "Editor is not reporting a TextKit 2 layout manager. Debug: \(debug)")
        XCTAssertTrue(
            debug.contains("bridge=UIKitTextKit2LayoutBridge"),
            "Editor is not reporting the UIKit TextKit 2 layout bridge. Debug: \(debug)"
        )
        XCTAssertTrue(debug.contains("bridgeVisible=true"), "Bridge did not report a visible range. Debug: \(debug)")
        XCTAssertTrue(debug.contains("bridgeContentRect=true"), "Bridge did not report content geometry. Debug: \(debug)")
        XCTAssertTrue(debug.contains("bridgeHitTest=true"), "Bridge did not report hit-test geometry. Debug: \(debug)")
        XCTAssertGreaterThan(
            try parseDebugInt("bridgeLines", from: debug),
            0,
            "Bridge did not report line-fragment geometry. Debug: \(debug)"
        )
    }

    func testInsertAndInputProbeKeepCaretNearEditorCenter() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-caret-centering"])
        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")

        let headingButton = button(for: DemoFeature(identifier: "markdown-tag-heading1", title: "Heading 1"), in: app)
        XCTAssertTrue(makeElementHittable(headingButton, in: app), "Heading 1 button was not hittable")
        headingButton.tap()
        XCTAssertTrue(waitForStatus("Inserted Heading 1", in: app))
        XCTAssertTrue(
            waitForEditorValue(containing: "Inserted H1 Heading", in: editor, timeout: 3),
            "Inserted heading did not land in the editor"
        )
        let insertDelta = try waitForCaretCenteringDelta(reason: "externalAppend", in: app, timeout: 3)
        XCTAssertLessThanOrEqual(abs(insertDelta), 90, "External insert caret is not centered enough")

        let typedMarker = "CENTERINGTYPETEST"
        inputProbeButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Inserted Input Probe", in: app))
        XCTAssertTrue(
            waitForEditorValue(containing: typedMarker, in: editor, timeout: 3),
            "Input probe marker did not land in the editor"
        )

        let valueAfterTyping = editorValue(editor) as NSString
        let headingRange = valueAfterTyping.range(of: "Inserted H1 Heading")
        let markerRange = valueAfterTyping.range(of: typedMarker)
        XCTAssertNotEqual(headingRange.location, NSNotFound)
        XCTAssertNotEqual(markerRange.location, NSNotFound)
        XCTAssertGreaterThan(markerRange.location, headingRange.location)

        let inputDelta = try waitForCaretCenteringDelta(reason: "externalAppend", in: app, timeout: 3)
        XCTAssertLessThanOrEqual(abs(inputDelta), 90, "Input probe caret is not centered enough")
    }

    func testRepeatedVerticalArrowKeysMoveCaretWithoutChangingText() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-caret-centering"])
        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForEditorValue(containing: "Caret centering fixture line 001", in: editor, timeout: 3),
            "Keyboard navigation fixture did not load"
        )
        inputProbeButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Inserted Input Probe", in: app))
        let initialCharacterCount = try readCharacterCount(from: characterCountElement(in: app))
        XCTAssertTrue(
            waitForEditorValue(containing: "CENTERINGTYPETEST", in: editor, timeout: 3),
            "Input probe marker did not focus the editor"
        )
        let markerRange = (editorValue(editor) as NSString).range(of: "CENTERINGTYPETEST")
        XCTAssertNotEqual(markerRange.location, NSNotFound, "Input probe marker is missing from the editor")
        let initialSelection = try waitForEditorSelection(
            reason: "externalAppend",
            in: app,
            timeout: 2,
            matching: { $0.length == 0 && $0.location >= markerRange.location }
        )
        XCTAssertEqual(initialSelection.length, 0, "Initial keyboard navigation selection should be an insertion point")
        XCTAssertTrue(initialSelection.debug.contains("firstResponder=true"), "Editor should keep focus before arrow navigation")

        for _ in 0..<4 {
            app.typeKey(.upArrow, modifierFlags: [])
        }
        let afterUpSelection = try waitForEditorSelection(
            reason: "selectionDidChange",
            in: app,
            timeout: 3,
            matching: { $0.location < initialSelection.location }
        )
        XCTAssertEqual(afterUpSelection.length, 0, "Up arrow navigation should leave an insertion point")
        XCTAssertTrue(afterUpSelection.debug.contains("firstResponder=true"), "Editor should keep focus after repeated Up arrows")

        for _ in 0..<2 {
            app.typeKey(.downArrow, modifierFlags: [])
        }
        let afterDownSelection = try waitForEditorSelection(
            reason: "selectionDidChange",
            in: app,
            timeout: 3,
            matching: { $0.location > afterUpSelection.location }
        )
        XCTAssertEqual(afterDownSelection.length, 0, "Down arrow navigation should leave an insertion point")
        XCTAssertTrue(afterDownSelection.debug.contains("firstResponder=true"), "Editor should keep focus after repeated Down arrows")
        XCTAssertEqual(
            try readCharacterCount(from: characterCountElement(in: app)),
            initialCharacterCount,
            "Repeated vertical arrow keys should not mutate the document"
        )
    }

    func testDefaultDocumentDownArrowFromDoneTaskKeepsCaretInsideCodeBlock() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-keyboard-navigation"])
        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(waitForEditorValue(containing: "Done task", in: editor, timeout: 3))
        XCTAssertFalse(editorValue(editor).contains("```swift"), "Default code block should start collapsed in WYSIWYG")
        let initialCharacterCount = try readCharacterCount(from: characterCountElement(in: app))

        focusDoneTaskButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Focused Done task", in: app))
        let focusedSelection = try waitForEditorSelection(
            reason: "setSelectionRequest",
            in: app,
            timeout: 2,
            matching: { $0.location > 0 && $0.length == 0 }
        )
        XCTAssertTrue(focusedSelection.debug.contains("firstResponder=true"))

        var enteredCodeBlock: EditorSelectionDebug?
        for _ in 0..<8 {
            app.typeKey(.downArrow, modifierFlags: [])
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            if let selection = currentEditorSelection(in: app),
               selection.debug.contains("reason=selectionDidChange"),
               selectionIsInsideSwiftCodeBlock(selection, editor: editor) {
                enteredCodeBlock = selection
                break
            }
        }

        guard let codeBlockSelection = enteredCodeBlock else {
            XCTFail("Repeated Down arrows did not place the caret inside the expanded code block. Value: \(editorValue(editor)); debug: \(editorDebug(in: app))")
            return
        }
        XCTAssertEqual(codeBlockSelection.length, 0, "Code block keyboard navigation should leave an insertion point")
        XCTAssertTrue(codeBlockSelection.debug.contains("firstResponder=true"), "Editor should keep focus inside the code block")

        app.typeKey(.downArrow, modifierFlags: [])
        let afterAdditionalDown = try waitForEditorSelection(
            reason: "selectionDidChange",
            in: app,
            timeout: 2,
            matching: { selection in
                selection.location >= codeBlockSelection.location
                    && selectionIsInsideSwiftCodeBlock(selection, editor: editor)
            }
        )
        XCTAssertEqual(afterAdditionalDown.length, 0, "Continuing Down inside the code block should keep an insertion point")
        XCTAssertEqual(
            try readCharacterCount(from: characterCountElement(in: app)),
            initialCharacterCount,
            "Keyboard navigation into the code block should not mutate the document"
        )
    }

    func testDownArrowTypeKeyPublishesKeyboardDispatchRoute() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-keyboard-navigation"])
        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(waitForEditorValue(containing: "Done task", in: editor, timeout: 3))

        focusDoneTaskButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Focused Done task", in: app))
        _ = try waitForEditorSelection(
            reason: "setSelectionRequest",
            in: app,
            timeout: 2,
            matching: { $0.location > 0 && $0.length == 0 }
        )

        app.typeKey(.downArrow, modifierFlags: [])
        let keyboardDebug = try waitForKeyboardDebug(
            in: app,
            timeout: 2,
            matching: { raw in
                raw.contains("key=down")
                    && raw.contains("handled=true")
                    && (
                        raw.contains("source=keyCommand")
                            || raw.contains("source=pressesBegan")
                            || raw.contains("source=pressesEnded")
                    )
            }
        )
        XCTAssertTrue(
            keyboardDebug.contains("firstResponder=true"),
            "Down arrow dispatch should keep editor focused. Keyboard debug: \(keyboardDebug)"
        )
        let afterSelection = try parseSelection(from: editorDebug(in: app))
        XCTAssertEqual(afterSelection.length, 0, "Down arrow dispatch should leave an insertion point")
    }

    func testSimulatedHeldDownArrowRepeatsFromDoneTaskIntoCodeBlock() throws {
        let holdRepeatCount = 6
        let app = launchDemo(extraArguments: [
            "--ui-testing-keyboard-navigation",
            "--ui-testing-keyboard-hold-repeat=\(holdRepeatCount)",
            "--ui-testing-keyboard-hold-initial-delay=0.05",
            "--ui-testing-keyboard-hold-interval=0.12"
        ])
        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(waitForEditorValue(containing: "Done task", in: editor, timeout: 3))
        let initialCharacterCount = try readCharacterCount(from: characterCountElement(in: app))

        focusDoneTaskButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Focused Done task", in: app))
        let focusedSelection = try waitForEditorSelection(
            reason: "setSelectionRequest",
            in: app,
            timeout: 2,
            matching: { $0.location > 0 && $0.length == 0 }
        )

        holdDownArrowButton(in: app).tap()
        XCTAssertTrue(
            waitForEditorValue(containing: "```swift", in: editor, timeout: 4),
            "Held Down arrow should activate the folded code block edit state. Value: \(editorValue(editor)); debug: \(editorDebug(in: app)); keyboard: \(keyboardDebug(in: app))"
        )

        let keyboardDebug = try waitForKeyboardDebug(
            in: app,
            timeout: 4,
            matching: { raw in
                raw.contains("source=holdComplete")
                    && raw.contains("key=down")
                    && raw.contains("applied=true")
            }
        )

        let afterHoldSelection = try parseSelection(from: keyboardDebug)
        XCTAssertTrue(
            selectionIsInsideSwiftCodeBlock(afterHoldSelection, editor: editor),
            "Held Down arrow should leave the caret inside the opened code block. Keyboard debug: \(keyboardDebug); editor debug: \(editorDebug(in: app)); value: \(editorValue(editor))"
        )
        XCTAssertGreaterThan(
            afterHoldSelection.location,
            focusedSelection.location,
            "Held Down arrow should move the caret forward. Keyboard debug: \(keyboardDebug); editor debug: \(editorDebug(in: app))"
        )
        XCTAssertEqual(afterHoldSelection.length, 0, "Held Down arrow should leave an insertion point")
        XCTAssertTrue(
            editorDebug(in: app).contains("firstResponder=true"),
            "Held Down arrow should keep the editor focused. Keyboard debug: \(keyboardDebug); editor debug: \(editorDebug(in: app))"
        )
        XCTAssertEqual(
            try readCharacterCount(from: characterCountElement(in: app)),
            initialCharacterCount,
            "Held Down arrow simulation should not mutate the document"
        )
    }

    func testSimulatedHeldUpArrowFromDefaultDocumentBottomMovesPastBlockquote() throws {
        let holdRepeatCount = 24
        let app = launchDemo(extraArguments: [
            "--ui-testing-keyboard-navigation",
            "--ui-testing-keyboard-hold-repeat=\(holdRepeatCount)",
            "--ui-testing-keyboard-hold-initial-delay=0.05",
            "--ui-testing-keyboard-hold-interval=0.08"
        ])
        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(waitForEditorValue(containing: "template processor", in: editor, timeout: 3))
        let initialCharacterCount = try readCharacterCount(from: characterCountElement(in: app))

        focusImageButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Focused Image", in: app))
        let focusedSelection = try waitForEditorSelection(
            reason: "setSelectionRequest",
            in: app,
            timeout: 2,
            matching: { $0.location > 0 && $0.length == 0 }
        )

        holdUpArrowButton(in: app).tap()
        let keyboardDebug = try waitForKeyboardDebug(
            in: app,
            timeout: 30,
            matching: { raw in
                raw.contains("source=holdComplete")
                    && raw.contains("key=up")
                    && raw.contains("applied=true")
                    && raw.contains("repeatCount=\(holdRepeatCount)")
            }
        )
        let afterHoldSelection = try parseSelection(from: keyboardDebug)
        let value = editorValue(editor) as NSString
        let blockquoteRange = value.range(of: "Blockquote sample")
        XCTAssertNotEqual(blockquoteRange.location, NSNotFound, "Default document should still expose Blockquote sample. Value: \(value)")
        XCTAssertLessThan(
            afterHoldSelection.location,
            blockquoteRange.location,
            "Held Up from the bottom should continue past Blockquote instead of bouncing back into lower source blocks. Keyboard debug: \(keyboardDebug); editor debug: \(editorDebug(in: app)); value: \(value)"
        )
        XCTAssertLessThan(
            afterHoldSelection.location,
            focusedSelection.location,
            "Held Up should move the caret backward from the bottom. Keyboard debug: \(keyboardDebug)"
        )
        XCTAssertFalse(
            selectionIsInsideSwiftCodeBlock(afterHoldSelection, editor: editor),
            "Held Up should not bounce back into the code block after reaching Blockquote. Keyboard debug: \(keyboardDebug); value: \(value)"
        )
        XCTAssertEqual(
            try readCharacterCount(from: characterCountElement(in: app)),
            initialCharacterCount,
            "Held Up arrow simulation should not mutate the document"
        )
    }

    func testKeyboardFrameShiftKeepsRenderedElementBoxesSyncedWithEditorViewport() throws {
        let app = launchDemo(extraArguments: ["--ui-testing-keyboard-viewport"])
        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(waitForEditorValue(containing: "template processor", in: editor, timeout: 3))

        let initialBoxes = try waitForRenderBoxes(in: app, timeout: 3) { boxes in
            boxes.contains { $0.kind == "codeBlock" }
                && boxes.contains { $0.kind == "table" }
                && boxes.contains { $0.kind == "image" }
                && boxes.contains { $0.kind == "horizontalRule" }
                && boxes.contains { $0.kind == "blockQuote" }
        }
        let initialByKind = boxesByKind(initialBoxes)
        XCTAssertNotNil(initialByKind["table"], "Default document should expose a table render box")
        XCTAssertNotNil(initialByKind["image"], "Default document should expose an image render box")
        let beforeByKind = initialByKind
        let imageBefore = try XCTUnwrap(beforeByKind["image"])
        let tableBefore = try XCTUnwrap(beforeByKind["table"])
        let codeBefore = try XCTUnwrap(beforeByKind["codeBlock"])

        focusImageButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Focused Image", in: app))
        simulateKeyboardButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Keyboard Frame Simulated", in: app))
        let afterKeyboardBoxes = try waitForRenderBoxes(in: app, timeout: 4) { boxes in
            let byKind = self.boxesByKind(boxes)
            guard let tableAfter = byKind["table"],
                  let imageAfter = byKind["image"],
                  let codeAfter = byKind["codeBlock"] else {
                return false
            }
            return imageBefore.rect.minY - imageAfter.rect.minY > 12
                && tableBefore.rect.minY - tableAfter.rect.minY > 12
                && codeBefore.rect.minY - codeAfter.rect.minY > 12
        }
        let afterByKind = boxesByKind(afterKeyboardBoxes)
        let imageAfter = try XCTUnwrap(afterByKind["image"])
        let tableAfter = try XCTUnwrap(afterByKind["table"])
        let codeAfter = try XCTUnwrap(afterByKind["codeBlock"])

        let imageDelta = imageBefore.rect.minY - imageAfter.rect.minY
        XCTAssertGreaterThan(imageDelta, 12, "Image render box should move upward after keyboard-triggered viewport shift")
        XCTAssertGreaterThan(tableBefore.rect.minY - tableAfter.rect.minY, 12, "Table render box should move with the same viewport shift as text")
        XCTAssertGreaterThan(codeBefore.rect.minY - codeAfter.rect.minY, 12, "Code block render box should move with the same viewport shift as text")

        for kind in ["blockQuote", "horizontalRule", "codeBlock", "table", "image"] {
            XCTAssertNotNil(afterByKind[kind], "Missing \(kind) render box after keyboard viewport shift")
        }
        XCTAssertLessThan(imageAfter.rect.minY, editor.frame.height, "Image render box should remain in editor coordinates after keyboard shift")
        XCTAssertLessThan(tableAfter.rect.minY, editor.frame.height, "Table render box should remain in editor coordinates after keyboard shift")
    }

    func testLandscapeKeyboardFrameShiftKeepsRenderedElementBoxesSyncedWithEditorViewport() throws {
        let previousOrientation = XCUIDevice.shared.orientation
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = launchDemo(extraArguments: ["--ui-testing-keyboard-viewport"])
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = previousOrientation.isValidInterfaceOrientation ? previousOrientation : .portrait
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing in landscape")
        XCTAssertTrue(waitForEditorValue(containing: "template processor", in: editor, timeout: 3))

        let initialBoxes = try waitForRenderBoxes(in: app, timeout: 4) { boxes in
            boxes.contains { $0.kind == "codeBlock" }
                && boxes.contains { $0.kind == "table" }
                && boxes.contains { $0.kind == "image" }
        }
        let beforeByKind = boxesByKind(initialBoxes)
        let imageBefore = try XCTUnwrap(beforeByKind["image"])
        let tableBefore = try XCTUnwrap(beforeByKind["table"])
        let codeBefore = try XCTUnwrap(beforeByKind["codeBlock"])

        focusImageButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Focused Image", in: app))
        simulateKeyboardButton(in: app).tap()
        XCTAssertTrue(waitForStatus("Keyboard Frame Simulated", in: app))

        let afterKeyboardBoxes = try waitForRenderBoxes(in: app, timeout: 5) { boxes in
            let byKind = self.boxesByKind(boxes)
            guard let tableAfter = byKind["table"],
                  let imageAfter = byKind["image"],
                  let codeAfter = byKind["codeBlock"] else {
                return false
            }
            let imageDelta = imageBefore.rect.minY - imageAfter.rect.minY
            let tableDelta = tableBefore.rect.minY - tableAfter.rect.minY
            let codeDelta = codeBefore.rect.minY - codeAfter.rect.minY
            return imageDelta > 12
                && tableDelta > 12
                && codeDelta > 12
                && imageAfter.rect.minY < editor.frame.height
                && tableAfter.rect.minY < editor.frame.height
                && codeAfter.rect.minY < editor.frame.height
        }
        let afterByKind = boxesByKind(afterKeyboardBoxes)
        let imageAfter = try XCTUnwrap(afterByKind["image"])
        let tableAfter = try XCTUnwrap(afterByKind["table"])
        let codeAfter = try XCTUnwrap(afterByKind["codeBlock"])

        XCTAssertLessThan(imageAfter.rect.minY, editor.frame.height, "Landscape image render box should remain in editor coordinates after keyboard shift")
        XCTAssertLessThan(tableAfter.rect.minY, editor.frame.height, "Landscape table render box should remain in editor coordinates after keyboard shift")
        XCTAssertLessThan(codeAfter.rect.minY, editor.frame.height, "Landscape code block render box should remain in editor coordinates after keyboard shift")
    }

    func testTableToolbarPositionStaysStableWhileFocusedInTable() throws {
        let editCase = try XCTUnwrap(editStateCases.first { $0.identifier == "table" })
        let app = launchDemo(extraArguments: ["--ui-testing-edit-state-case=table"])
        defer { app.terminate() }

        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing")
        XCTAssertTrue(
            waitForFixtureLoaded(for: editCase, in: app, editor: editor, timeout: 3),
            "Table fixture did not load. Value: \(editorValue(editor)); renderBoxes: \(renderBoxesDebug(in: app))"
        )

        clickRenderedBox(for: editCase, in: app, editor: editor)
        let toolbar = app.descendants(matching: .any)["markdown-table-toolbar"]
        XCTAssertTrue(toolbar.waitForExistence(timeout: 3), "Table toolbar is missing after focusing table")
        XCTAssertLessThanOrEqual(
            toolbar.frame.height,
            72,
            "Table toolbar should stay compact instead of expanding to the editor height. Frame: \(toolbar.frame)"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["markdown-table-toolbar-scroll-left"].exists,
            "iOS table toolbar should not show a left scroll button while focused"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["markdown-table-toolbar-scroll-right"].exists,
            "iOS table toolbar should not show a right scroll button while focused"
        )

        var frames = [toolbar.frame]
        for _ in 0..<5 {
            clickRenderedBox(for: editCase, in: app, editor: editor)
            XCTAssertTrue(toolbar.waitForExistence(timeout: 1), "Table toolbar disappeared while table remained focused")
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            frames.append(toolbar.frame)
        }

        let minX = frames.map(\.minX).min() ?? 0
        let maxX = frames.map(\.minX).max() ?? 0
        let minY = frames.map(\.minY).min() ?? 0
        let maxY = frames.map(\.minY).max() ?? 0
        XCTAssertLessThanOrEqual(maxX - minX, 2, "Table toolbar x-position should not jump while focus remains in the same table. Frames: \(frames)")
        XCTAssertLessThanOrEqual(maxY - minY, 2, "Table toolbar y-position should not jump while focus remains in the same table. Frames: \(frames)")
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
    func testUnorderedListEditStateLifecycle() throws { try runEditStateLifecycle("unorderedList") }
    func testOrderedListEditStateLifecycle() throws { try runEditStateLifecycle("orderedList") }
    func testTaskListEditStateLifecycle() throws { try runEditStateLifecycle("taskList") }
    func testTableEditStateLifecycle() throws { try runTableToolbarResizeScenario() }
    func testTableToolbarShowSource() throws { try runTableToolbarShowSourceScenario() }
    func testImageEditStateLifecycle() throws { try runEditStateLifecycle("image") }
    func testHorizontalRuleEditStateLifecycle() throws { try runEditStateLifecycle("horizontalRule") }
    func testMermaidEditStateLifecycle() throws { try runEditStateLifecycle("mermaid") }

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

        _ = try demoRoot(in: app)
        let editor = editorElement(in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "Editor text view is missing for \(editCase.title)")
        XCTAssertTrue(
            waitForFixtureLoaded(for: editCase, in: app, editor: editor, timeout: 3),
            "\(editCase.title) fixture did not load. Value: \(editorValue(editor)); renderBoxes: \(renderBoxesDebug(in: app))"
        )
        if let hiddenSourceProbe = editCase.hiddenSourceProbe {
            XCTAssertFalse(
                editorValue(editor).contains(hiddenSourceProbe),
                "\(editCase.title) source marker should be hidden before entering edit state"
            )
        }

        XCTAssertTrue(
            exposeSource(for: editCase, in: app, editor: editor),
            "\(editCase.title) did not enter source edit state. Value: \(editorValue(editor)); renderBoxes: \(renderBoxesDebug(in: app))"
        )
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 2),
            "\(editCase.title) source edit state was not stable after entry. Value: \(editorValue(editor)); renderBoxes: \(renderBoxesDebug(in: app))"
        )

        XCTAssertTrue(
            exitSource(for: editCase, in: app, editor: editor, expectsOriginalSourceHidden: true),
            "\(editCase.title) did not exit source edit state after entry. Value: \(editorValue(editor)); renderBoxes: \(renderBoxesDebug(in: app))"
        )

        XCTAssertTrue(resetEditStateFixture(for: editCase, in: app, editor: editor), "\(editCase.title) fixture did not reset before text input")
        XCTAssertTrue(exposeSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not re-enter source edit state before text input")
        requestLifecycleInsertion(
            "markdown-action-lifecycle-insert-text",
            marker: "LIFECYCLETEXT",
            editCase: editCase,
            in: app,
            editor: editor
        )
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1),
            "\(editCase.title) source edit state collapsed after text insertion. Value: \(editorValue(editor)); debug: \(editorDebug(in: app)); editDebug: \(editStateDebug(in: app)); renderBoxes: \(renderBoxesDebug(in: app))"
        )
        requestLifecycleInsertion(
            "markdown-action-lifecycle-insert-element",
            marker: "LIFECYCLEELEMENT",
            editCase: editCase,
            in: app,
            editor: editor
        )
        XCTAssertTrue(
            waitForEditorValue(containing: "LIFECYCLEELEMENT", in: editor, timeout: 3),
            "\(editCase.title) did not accept markdown element input while in edit state. Value: \(editorValue(editor)); debug: \(editorDebug(in: app)); editDebug: \(editStateDebug(in: app)); renderBoxes: \(renderBoxesDebug(in: app))"
        )
        XCTAssertTrue(exitSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not exit source edit state after text and element input")

        XCTAssertTrue(resetEditStateFixture(for: editCase, in: app, editor: editor), "\(editCase.title) fixture did not reset before keyboard movement")
        XCTAssertTrue(exposeSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not re-enter source edit state before keyboard movement")
        editor.typeKey(editCase.keyboardMoveKey, modifierFlags: [])
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1),
            "\(editCase.title) source edit state collapsed after keyboard movement. Value: \(editorValue(editor)); debug: \(editorDebug(in: app)); editDebug: \(editStateDebug(in: app))"
        )
        requestLifecycleInsertion(
            "markdown-action-lifecycle-insert-move",
            marker: "LIFECYCLEMOVE",
            editCase: editCase,
            in: app,
            editor: editor
        )
        XCTAssertTrue(exitSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not exit source edit state after keyboard movement")

        XCTAssertTrue(resetEditStateFixture(for: editCase, in: app, editor: editor), "\(editCase.title) fixture did not reset before touch cursor movement")
        XCTAssertTrue(exposeSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not re-enter source edit state before touch cursor movement")
        clickRenderedBox(for: editCase, in: app, editor: editor)
        XCTAssertTrue(
            waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1),
            "\(editCase.title) source edit state collapsed after touch cursor movement. Value: \(editorValue(editor)); debug: \(editorDebug(in: app)); editDebug: \(editStateDebug(in: app))"
        )
        requestLifecycleInsertion(
            "markdown-action-lifecycle-insert-click",
            marker: "LIFECYCLECLICK",
            editCase: editCase,
            in: app,
            editor: editor
        )
        XCTAssertTrue(exitSource(for: editCase, in: app, editor: editor), "\(editCase.title) did not exit source edit state after touch cursor movement")
    }

    private func launchDemo(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"] + extraArguments
        app.launch()
        return app
    }

    private func demoRoot(in app: XCUIApplication) throws -> XCUIElement {
        XCTAssertTrue(
            app.staticTexts["MarkdownEngine Demo"].waitForExistence(timeout: 8),
            "Demo root did not appear"
        )
        return app
    }

    private func tagPalette(in app: XCUIApplication) -> XCUIElement {
        app.scrollViews["markdown-demo-tag-palette"]
    }

    private func button(for feature: DemoFeature, in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.buttons[feature.identifier]
        if identifierMatch.exists {
            return identifierMatch
        }
        return app.buttons[feature.title]
    }

    private func makeElementHittable(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        if element.waitForExistence(timeout: 1), element.isHittable {
            return true
        }

        let palette = tagPalette(in: app)
        for _ in 0..<14 {
            if element.exists, element.isHittable {
                return true
            }
            if palette.exists {
                if palette.frame.width > palette.frame.height {
                    palette.swipeLeft()
                } else {
                    palette.swipeUp()
                }
            } else {
                app.swipeUp()
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }

        for _ in 0..<6 {
            if element.exists, element.isHittable {
                return true
            }
            if palette.exists {
                if palette.frame.width > palette.frame.height {
                    palette.swipeRight()
                } else {
                    palette.swipeDown()
                }
            } else {
                app.swipeDown()
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }

        return element.exists && element.isHittable
    }

    private func resetButton(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.buttons["markdown-action-reset"]
        if identifierMatch.exists {
            return identifierMatch
        }
        return app.buttons["Reset"]
    }

    private func inputProbeButton(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.buttons["markdown-action-input-probe"]
        if identifierMatch.exists {
            return identifierMatch
        }
        return app.buttons["Input Probe"]
    }

    private func focusDoneTaskButton(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.buttons["markdown-action-focus-done-task"]
        if identifierMatch.exists {
            return identifierMatch
        }
        return app.buttons["Focus Done"]
    }

    private func holdDownArrowButton(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.buttons["markdown-action-hold-down"]
        if identifierMatch.exists {
            return identifierMatch
        }
        return app.buttons["Hold Down"]
    }

    private func holdUpArrowButton(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.buttons["markdown-action-hold-up"]
        if identifierMatch.exists {
            return identifierMatch
        }
        return app.buttons["Hold Up"]
    }

    private func focusImageButton(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.buttons["markdown-action-focus-image"]
        if identifierMatch.exists {
            return identifierMatch
        }
        return app.buttons["Focus Image"]
    }

    private func simulateKeyboardButton(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.buttons["markdown-action-simulate-keyboard"]
        if identifierMatch.exists {
            return identifierMatch
        }
        return app.buttons["Show Keyboard"]
    }

    private func characterCountElement(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.descendants(matching: .any)["markdown-demo-character-count"]
        if identifierMatch.waitForExistence(timeout: 1) {
            return identifierMatch
        }
        return app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Characters:")).firstMatch
    }

    private func editorElement(in app: XCUIApplication) -> XCUIElement {
        let identifierMatch = app.textViews["markdown-native-text-view"]
        if identifierMatch.waitForExistence(timeout: 1) {
            return identifierMatch
        }
        let legacyIdentifierMatch = app.textViews["markdown-demo-editor"]
        if legacyIdentifierMatch.waitForExistence(timeout: 1) {
            return legacyIdentifierMatch
        }
        return app.textViews.firstMatch
    }

    private func waitForStatus(_ expected: String, in app: XCUIApplication) -> Bool {
        let status = app.descendants(matching: .any)["markdown-demo-status"]
        if status.waitForExistence(timeout: 1),
           status.waitForLabel(expected, timeout: 1) {
            return true
        }
        return app.staticTexts[expected].waitForExistence(timeout: 1)
    }

    private func waitForImageURL(containing expected: String, in app: XCUIApplication) -> Bool {
        let debugIdentifiers = [
            "markdown-demo-image-url",
            "markdown-demo-image-url-visible"
        ]
        let editor = editorElement(in: app)
        guard debugIdentifiers.contains(where: { app.descendants(matching: .any)[$0].waitForExistence(timeout: 1) })
            || editor.waitForExistence(timeout: 1) else { return false }

        let deadline = Date().addingTimeInterval(3)
        repeat {
            for identifier in debugIdentifiers {
                let element = app.descendants(matching: .any)[identifier]
                guard element.exists else { continue }
                let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
                if raw.contains(expected) {
                    return true
                }
            }
            if editorValue(editor).contains(expected) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return false
    }

    private func editorDebug(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["markdown-demo-editor-debug"]
        guard element.waitForExistence(timeout: 1) else { return "Editor debug label missing" }
        return element.label.isEmpty ? (element.value as? String ?? "") : element.label
    }

    private func editStateDebug(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["markdown-demo-edit-state-debug"]
        guard element.waitForExistence(timeout: 1) else { return "Edit state debug label missing" }
        return element.label.isEmpty ? (element.value as? String ?? "") : element.label
    }

    private func keyboardDebug(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["markdown-demo-keyboard-debug"]
        guard element.waitForExistence(timeout: 1) else { return "Keyboard debug label missing" }
        return element.label.isEmpty ? (element.value as? String ?? "") : element.label
    }

    private func renderBoxesDebug(in app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["markdown-demo-render-box-debug"]
        guard element.waitForExistence(timeout: 1) else { return "Render box debug label missing" }
        return element.label.isEmpty ? (element.value as? String ?? "") : element.label
    }

    private func waitForEditorDebug(
        reason expectedReason: String,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) throws -> String {
        let element = app.descendants(matching: .any)["markdown-demo-editor-debug"]
        XCTAssertTrue(element.waitForExistence(timeout: 2), "Editor debug label is missing")

        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
            if raw.contains("reason=\(expectedReason)") {
                return raw
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
        XCTFail("Editor debug did not reach reason=\(expectedReason). Last value: \(raw)")
        return raw
    }

    private func parseSelectionLocation(from debug: String) throws -> Int {
        try parseSelection(from: debug).location
    }

    private func waitForEditorSelection(
        reason expectedReason: String,
        in app: XCUIApplication,
        timeout: TimeInterval,
        matching predicate: (EditorSelectionDebug) -> Bool
    ) throws -> EditorSelectionDebug {
        let element = app.descendants(matching: .any)["markdown-demo-editor-debug"]
        XCTAssertTrue(element.waitForExistence(timeout: 2), "Editor debug label is missing")

        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
            if raw.contains("reason=\(expectedReason)") {
                let selection = try parseSelection(from: raw)
                if predicate(selection) {
                    return selection
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
        XCTFail("Editor debug did not reach reason=\(expectedReason) with the expected selection. Last value: \(raw)")
        return try parseSelection(from: raw)
    }

    private func waitForKeyboardDebug(
        in app: XCUIApplication,
        timeout: TimeInterval,
        matching predicate: (String) -> Bool
    ) throws -> String {
        let element = app.descendants(matching: .any)["markdown-demo-keyboard-debug"]
        XCTAssertTrue(element.waitForExistence(timeout: 2), "Keyboard debug label is missing")

        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
            if predicate(raw) {
                return raw
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
        XCTFail("Keyboard debug did not reach the expected state. Last value: \(raw); editor debug: \(editorDebug(in: app))")
        return raw
    }

    private func parseSelection(from debug: String) throws -> EditorSelectionDebug {
        guard let selectionPart = debug.components(separatedBy: "selection=").dropFirst().first else {
            XCTFail("Could not parse selection from '\(debug)'")
            return EditorSelectionDebug(debug: debug, location: 0, length: 0)
        }
        let selectionToken = selectionPart.split(separator: " ").first.map(String.init) ?? ""
        let pieces = selectionToken.split(separator: ",").map(String.init)
        guard pieces.count == 2,
              let location = Int(pieces[0]),
              let length = Int(pieces[1]) else {
            XCTFail("Could not parse selection from '\(debug)'")
            return EditorSelectionDebug(debug: debug, location: 0, length: 0)
        }
        return EditorSelectionDebug(debug: debug, location: location, length: length)
    }

    private func parseDebugInt(_ key: String, from debug: String) throws -> Int {
        guard let rawValue = debug.components(separatedBy: "\(key)=").dropFirst().first?
            .split(separator: " ")
            .first,
              let value = Int(rawValue) else {
            XCTFail("Could not parse \(key) from '\(debug)'")
            return 0
        }
        return value
    }

    private func currentEditorSelection(in app: XCUIApplication) -> EditorSelectionDebug? {
        try? parseSelection(from: editorDebug(in: app))
    }

    private func selectionIsInsideSwiftCodeBlock(_ selection: EditorSelectionDebug, editor: XCUIElement) -> Bool {
        let value = editorValue(editor) as NSString
        let openingFence = value.range(of: "```swift")
        guard openingFence.location != NSNotFound else { return false }
        let closingSearchRange = NSRange(
            location: NSMaxRange(openingFence),
            length: max(0, value.length - NSMaxRange(openingFence))
        )
        let closingFence = value.range(of: "```", options: [], range: closingSearchRange)
        guard closingFence.location != NSNotFound else { return false }
        return selection.location > openingFence.location
            && selection.location < NSMaxRange(closingFence)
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

    private func editorValue(_ editor: XCUIElement) -> String {
        if let value = editor.value as? String {
            return value
        }
        return editor.label
    }

    private func exposeSource(for editCase: EditStateCase, in app: XCUIApplication, editor: XCUIElement) -> Bool {
        if let box = waitForRenderBox(for: editCase, in: app, timeout: 2) {
            click(box, in: editor)
            if waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1.2) {
                return true
            }
        }
        for offset in editCase.activationOffsets + EditStateCase.defaultActivationOffsets {
            editor.coordinate(withNormalizedOffset: offset).tap()
            if waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 0.8) {
                return true
            }
        }
        lifecycleActionButton("markdown-action-lifecycle-select-source", in: app).tap()
        if waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1.2) {
            return true
        }
        if editCase.identifier == "blockquote" {
            lifecycleActionButton("markdown-action-lifecycle-select-blockquote-end", in: app).tap()
            if waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 1.2) {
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
        resetButton(in: app).tap()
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
            "\(editCase.title) source edit state was not visible before inserting \(marker). Value: \(editorValue(editor)); debug: \(editorDebug(in: app)); editDebug: \(editStateDebug(in: app)); renderBoxes: \(renderBoxesDebug(in: app))",
            file: file,
            line: line
        )
        pasteText(text, in: app, focusedElement: editor)
        if !waitForEditorValue(containing: marker, in: editor, timeout: 1) {
            _ = ensureSourceVisible(for: editCase, in: app, editor: editor)
            if let activeBox = waitForRenderBox(for: editCase, in: app, timeout: 0.5, activeOnly: true) {
                click(activeBox, in: editor)
                _ = waitForSourceVisible(for: editCase, in: app, editor: editor, timeout: 0.5)
            }
            pasteText(text, in: app, focusedElement: editor)
        }
        XCTAssertTrue(
            waitForEditorValue(containing: marker, in: editor, timeout: 3),
            "\(editCase.title) did not accept \(marker) while in edit state. Value: \(editorValue(editor)); debug: \(editorDebug(in: app)); editDebug: \(editStateDebug(in: app)); renderBoxes: \(renderBoxesDebug(in: app))",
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
        if let activeBox = waitForRenderBox(for: editCase, in: app, timeout: 0.5, activeOnly: true) {
            clickOutside(activeBox, in: editor)
        } else {
            editor.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.86)).tap()
        }
        if !waitForSourceInactive(for: editCase, in: app, timeout: 2) {
            lifecycleActionButton("markdown-action-lifecycle-select-outside", in: app).tap()
            guard waitForSourceInactive(for: editCase, in: app, timeout: 2) else {
                return false
            }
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
            editCase.clickMoveOffset.coordinate(in: editor).tap()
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
            .tap()
    }

    private func clickOutside(_ box: RenderElementBox, in editor: XCUIElement) {
        let frame = editor.frame
        let maxX = frame.width > 8 ? frame.width - 4 : 80
        let maxY = frame.height > 8 ? frame.height - 4 : box.rect.maxY + 48
        let x = min(max(CGFloat(80), 4), max(4, maxX))
        let belowY = box.rect.maxY + 48
        let aboveY = box.rect.minY - 36
        let rawY = belowY <= maxY ? belowY : aboveY
        let y = min(max(rawY, 4), max(4, maxY))
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: x, dy: y))
            .tap()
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

    private func waitForRenderBoxes(
        in app: XCUIApplication,
        timeout: TimeInterval,
        matching predicate: ([RenderElementBox]) -> Bool
    ) throws -> [RenderElementBox] {
        let element = app.descendants(matching: .any)["markdown-demo-render-box-debug"]
        XCTAssertTrue(element.waitForExistence(timeout: 2), "Render box debug label is missing")

        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let boxes = parseRenderBoxes(from: renderBoxesDebug(in: app))
            if predicate(boxes) {
                return boxes
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        let raw = renderBoxesDebug(in: app)
        XCTFail("Render boxes did not reach expected state. Last value: \(raw)")
        return parseRenderBoxes(from: raw)
    }

    private func boxesByKind(_ boxes: [RenderElementBox]) -> [String: RenderElementBox] {
        var result: [String: RenderElementBox] = [:]
        for box in boxes {
            result[box.kind] = box
        }
        return result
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
                    rect: CGRect(
                        x: CGFloat(values[0]),
                        y: CGFloat(values[1]),
                        width: CGFloat(values[2]),
                        height: CGFloat(values[3])
                    )
                )
            }
    }

    private func lifecycleActionButton(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 2), "Missing lifecycle action button \(identifier)")
        return button
    }

    private func requestLifecycleInsertion(
        _ identifier: String,
        marker: String,
        editCase: EditStateCase,
        in app: XCUIApplication,
        editor: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let button = lifecycleActionButton(identifier, in: app)
        button.tap()
        let completed = waitForLifecycleCompletion(in: app, timeout: 1)
        let acceptedInDisplay = waitForEditorValue(containing: marker, in: editor, timeout: 3)
        let acceptedInStorage = waitForEditStateDebug(containing: "containsInsertedText=true", in: app, timeout: 1)
        XCTAssertTrue(
            acceptedInDisplay || acceptedInStorage,
            "\(editCase.title) did not accept \(marker) while in edit state. Completion observed: \(completed). Value: \(editorValue(editor)); debug: \(editorDebug(in: app)); editDebug: \(editStateDebug(in: app))",
            file: file,
            line: line
        )
    }

    private func waitForEditStateDebug(containing expected: String, in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if editStateDebug(in: app).contains(expected) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return editStateDebug(in: app).contains(expected)
    }

    private func waitForLifecycleCompletion(in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let debug = editStateDebug(in: app)
            if debug.contains("completed applied=true") {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return editStateDebug(in: app).contains("completed applied=true")
    }

    private func pasteText(_ text: String, in app: XCUIApplication, focusedElement: XCUIElement? = nil) {
        UIPasteboard.general.string = text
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
        let raw = try waitForCaretReveal(reason: expectedReason, in: app, timeout: timeout)
        if let delta = caretCenteringDelta(from: raw) {
            return delta
        }
        XCTFail("Caret centering debug did not include a delta. Last value: \(raw)")
        return .infinity
    }

    private func waitForCaretReveal(
        reason expectedReason: String,
        in app: XCUIApplication,
        timeout: TimeInterval
    ) throws -> String {
        let element = app.descendants(matching: .any)["markdown-demo-caret-centering-debug"]
        XCTAssertTrue(element.waitForExistence(timeout: 2), "Caret centering debug label is missing")

        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
            if raw.contains("reason=\(expectedReason)") {
                return raw
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline

        let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
        XCTFail("Caret centering debug did not reach reason=\(expectedReason). Last value: \(raw)")
        return raw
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
        XCTAssertGreaterThan(data.count, 18_000, "Screenshot for \(context) is unexpectedly small", file: file, line: line)

        guard
            let image = UIImage(data: data),
            let cgImage = image.cgImage,
            let providerData = cgImage.dataProvider?.data,
            let bytes = CFDataGetBytePtr(providerData)
        else {
            XCTFail("Could not decode screenshot for \(context)", file: file, line: line)
            return
        }

        let bytesPerPixel = max(1, cgImage.bitsPerPixel / 8)
        let xStep = max(1, cgImage.width / 80)
        let yStep = max(1, cgImage.height / 80)
        var sampledPixels = 0
        var nonBlankPixels = 0
        var colorBuckets = Set<Int>()

        for y in stride(from: 0, to: cgImage.height, by: yStep) {
            for x in stride(from: 0, to: cgImage.width, by: xStep) {
                let offset = y * cgImage.bytesPerRow + x * bytesPerPixel
                let red = Int(bytes[offset])
                let green = bytesPerPixel > 1 ? Int(bytes[offset + 1]) : red
                let blue = bytesPerPixel > 2 ? Int(bytes[offset + 2]) : red
                let alpha = bytesPerPixel > 3 ? Int(bytes[offset + 3]) : 255
                sampledPixels += 1
                let brightness = Double(red + green + blue) / (3.0 * 255.0)
                if alpha > 25 && brightness < 0.96 {
                    nonBlankPixels += 1
                }
                let bucket = ((red / 51) << 8) | ((green / 51) << 4) | (blue / 51)
                colorBuckets.insert(bucket)
            }
        }

        XCTAssertGreaterThan(sampledPixels, 100, "Screenshot for \(context) has too few sampled pixels", file: file, line: line)
        XCTAssertGreaterThan(nonBlankPixels, 50, "Screenshot for \(context) appears blank", file: file, line: line)
        XCTAssertGreaterThan(colorBuckets.count, 4, "Screenshot for \(context) has too little visual variation", file: file, line: line)
    }
}

private struct EditorSelectionDebug {
    let debug: String
    let location: Int
    let length: Int
}

private struct DemoFeature {
    let identifier: String
    let title: String
}

private struct RepresentativeMarkdownFixture {
    let identifier: String
    let visibleProbe: String
}

private struct EditStateCase {
    static let defaultActivationOffsets = [
        CGVector(dx: 0.06, dy: 0.12),
        CGVector(dx: 0.12, dy: 0.12),
        CGVector(dx: 0.24, dy: 0.12),
        CGVector(dx: 0.36, dy: 0.14),
        CGVector(dx: 0.50, dy: 0.15),
        CGVector(dx: 0.08, dy: 0.18),
        CGVector(dx: 0.24, dy: 0.18),
        CGVector(dx: 0.42, dy: 0.22)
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
    let rect: CGRect

    func matches(_ editCase: EditStateCase) -> Bool {
        kind == editCase.debugKind
            && (
                source.contains(editCase.sourceProbe)
                    || display.contains(editCase.renderedProbe)
                    || source.contains(editCase.renderedProbe)
            )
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
