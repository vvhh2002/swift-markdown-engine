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

            driver.clickAndAssertExpectedState(
                for: element,
                box: box,
                in: editor,
                app: app,
                position: .center
            )
        }
    }
}
