import XCTest

final class MarkdownEngineElementActivationUITests: XCTestCase {
    private lazy var driver = MarkdownDemoUITestDriver(testCase: self)

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testClickingEachElementEntersExpectedState() throws {
        for element in driver.filteredElements() {
            let app = driver.launch(arguments: ["--ui-testing-edit-state-case=\(element.identifier)"])
            defer { app.terminate() }

            let editor = driver.waitForReady(app)
            driver.revealSingleElementTarget(in: app)
            guard let box = driver.waitForElementBox(element, in: app) else {
                XCTFail("Missing render box for \(element.title). Render boxes: \(driver.renderBoxesDebug(in: app))")
                continue
            }
            driver.assertRenderBoxClearsLineNumberGutter(box, in: app)

            driver.clickAndAssertExpectedState(
                for: element,
                box: box,
                in: editor,
                app: app,
                position: .center
            )
        }
    }

    func testLockedRowHeightRenderedTableReportsOverflowState() throws {
        let table = try XCTUnwrap(MarkdownElementCase.all.first { $0.identifier == "table" })
        let app = driver.launch(arguments: [
            "--ui-testing-edit-state-case=table",
            "--ui-testing-sample-fixture=table-overflow",
            "--markdown-engine-rendered-table-locked-row-height=24"
        ])
        defer { app.terminate() }

        _ = driver.waitForReady(app)
        _ = try XCTUnwrap(
            driver.waitForRenderBoxes(in: app, timeout: 4).first { $0.kind == table.kind },
            "Missing table render box. Render boxes: \(driver.renderBoxesDebug(in: app))"
        )

        driver.assertRenderedTableLockedOverflowDebug(in: app)
    }
}
