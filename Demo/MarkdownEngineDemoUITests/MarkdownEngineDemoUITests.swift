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

    override func setUpWithError() throws {
        continueAfterFailure = false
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

    private func launchDemo() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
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

    private func waitForStatus(_ expected: String, in app: XCUIApplication) -> Bool {
        if app.staticTexts[expected].waitForExistence(timeout: 2) {
            return true
        }
        return app.descendants(matching: .any)["markdown-demo-status"].waitForLabel(expected, timeout: 0.5)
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
