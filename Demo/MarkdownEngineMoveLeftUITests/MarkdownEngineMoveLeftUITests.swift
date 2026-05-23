import XCTest

final class MarkdownEngineMoveLeftUITests: XCTestCase {
    private lazy var driver = MarkdownDemoUITestDriver(testCase: self)

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLeftArrowFromEndOfEachElementAcrossElementPairs() throws {
        for element in driver.filteredElements() {
            let app = driver.launch(arguments: ["--ui-testing-navigation-left-case=\(element.identifier)"])
            defer { app.terminate() }

            let editor = driver.waitForReady(app)
            let otherElements = driver.filteredOtherElements(excluding: element)
            for (index, other) in otherElements.enumerated() {
                if index > 0 {
                    driver.clearNavigationState(in: app, navigationIndex: index - 1)
                }
                driver.revealNavigationTarget(in: app, occurrenceIndex: index, advancing: index > 0)
                guard let box = driver.waitForNavigationTargetElementBox(element, occurrenceIndex: index, in: app, editor: editor, position: .end) else {
                    XCTFail("Missing visible render box for \(element.title) before \(other.title). Render boxes: \(driver.renderBoxesDebug(in: app))")
                    continue
                }

                driver.clickAndAssertExpectedState(
                    for: element,
                    box: box,
                    in: editor,
                    app: app,
                    position: .end,
                    allowsMutatedSource: true
                )
                editor.typeKey(.leftArrow, modifierFlags: [])
                driver.assertExpectedState(
                    for: element,
                    app: app,
                    editor: editor,
                    targetBox: box,
                    allowsMutatedSource: true,
                    tableExpectedState: .sourceMode
                )
                driver.assertSelectionStorageLocation(
                    in: app,
                    inside: box.storageRange,
                    beforeRangeEnd: true
                )
            }
        }
    }
}
