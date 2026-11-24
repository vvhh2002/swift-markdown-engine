import XCTest

final class MarkdownEngineArrowUpNavigationUITests: XCTestCase {
    private lazy var driver = MarkdownDemoUITestDriver(testCase: self)

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testRepeatedUpArrowFromDocumentEndReachesFirstElement() throws {
        let app = driver.launch(arguments: ["--ui-testing-navigation-up"])
        defer { app.terminate() }

        let editor = driver.waitForReady(app)
        let firstElement = try XCTUnwrap(MarkdownElementCase.all.first)

        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.9)).click()
        editor.typeKey(.downArrow, modifierFlags: .command)
        for _ in 0..<120 {
            editor.typeKey(.upArrow, modifierFlags: [])
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }

        let marker = "UP_CURSOR_REACHED_FIRST_"
        driver.paste(marker, in: app)
        XCTAssertTrue(
            driver.waitForNavigationDebug(
                containing: marker + driver.escapedDebugText(firstElement.sourceStartProbe),
                in: app
            ) || driver.waitForNavigationDebug(containing: driver.escapedDebugText(firstElement.sourceStartProbe) + marker, in: app),
            "Repeated Up Arrow did not move the cursor to the first element. Debug: \(driver.navigationDebug(in: app))"
        )
        driver.assertExpectedState(
            for: firstElement,
            app: app,
            editor: editor,
            tableExpectedState: .cellSourceMode
        )
    }
}
