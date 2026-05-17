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

    private func editorValue(_ editor: XCUIElement) -> String {
        if let value = editor.value as? String {
            return value
        }
        return editor.label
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
