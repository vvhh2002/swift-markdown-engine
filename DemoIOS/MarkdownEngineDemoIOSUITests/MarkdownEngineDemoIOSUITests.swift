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
        EditStateCase(identifier: "wikiLink", title: "Wiki Link", renderedProbe: "Lifecycle Wiki", sourceProbe: "[[Lifecycle Wiki|lifecycle-wiki]]", hiddenSourceProbe: "[["),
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
    func testTableEditStateLifecycle() throws { try runEditStateLifecycle("table") }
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
        for _ in 0..<12 {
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
        let element = app.descendants(matching: .any)["markdown-demo-image-url"]
        guard element.waitForExistence(timeout: 2) else { return false }
        let deadline = Date().addingTimeInterval(3)
        repeat {
            let raw = element.label.isEmpty ? (element.value as? String ?? "") : element.label
            if raw.contains(expected) {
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
        guard let selectionPart = debug.components(separatedBy: "selection=").dropFirst().first else {
            XCTFail("Could not parse selection from '\(debug)'")
            return 0
        }
        let locationToken = selectionPart.split(separator: ",").first.map(String.init) ?? ""
        guard let location = Int(locationToken) else {
            XCTFail("Could not parse selection location from '\(debug)'")
            return 0
        }
        return location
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
        XCTAssertTrue(
            waitForEditorValue(containing: marker, in: editor, timeout: 3),
            "\(editCase.title) did not accept \(marker) while in edit state. Completion observed: \(completed). Value: \(editorValue(editor)); debug: \(editorDebug(in: app)); editDebug: \(editStateDebug(in: app))",
            file: file,
            line: line
        )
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

private struct DemoFeature {
    let identifier: String
    let title: String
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
