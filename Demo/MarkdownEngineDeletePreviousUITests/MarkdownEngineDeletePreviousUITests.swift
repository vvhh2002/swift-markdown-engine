import XCTest

final class MarkdownEngineDeletePreviousUITests: XCTestCase {
    private lazy var driver = MarkdownDemoUITestDriver(testCase: self)

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDeleteAtStartOfEachElementAcrossElementPairs() throws {
        for element in driver.filteredElements() {
            let app = driver.launch(arguments: ["--ui-testing-navigation-delete-case=\(element.identifier)"])
            defer { app.terminate() }

            let editor = driver.waitForReady(app)
            let otherElements = driver.filteredOtherElements(excluding: element)
            for (index, other) in otherElements.enumerated() {
                if index > 0 {
                    driver.clearNavigationState(in: app, navigationIndex: index - 1)
                }
                driver.revealNavigationTarget(in: app, occurrenceIndex: index, advancing: index > 0)
                guard let box = driver.waitForNavigationTargetElementBox(element, occurrenceIndex: index, in: app, editor: editor, position: .start) else {
                    XCTFail("Missing visible render box for \(element.title) after \(other.title). Render boxes: \(driver.renderBoxesDebug(in: app))")
                    continue
                }
                let documentBeforeDelete = driver.navigationDebug(in: app)

                let selectionBeforeDelete: MarkdownSelectionDebug?
                if element.usesPlainTextLineStartForDelete {
                    XCTAssertTrue(
                        driver.click(box, in: app, editor: editor, position: element.deleteLineStartClickPosition),
                        "Failed to click line start for \(element.title). \(driver.pointerClickDebug(in: app))"
                    )
                    selectionBeforeDelete = driver.waitForCollapsedLineStartSelection(before: box, in: app)
                } else {
                    driver.clickAndAssertExpectedState(
                        for: element,
                        box: box,
                        in: editor,
                        app: app,
                        position: .start
                    )
                    selectionBeforeDelete = driver.waitForCollapsedSelection(in: app, targetBox: box)
                }
                guard let selectionBeforeDelete else {
                    XCTFail("Missing collapsed target selection before Delete. Debug: \(driver.selectionDebug(in: app))")
                    continue
                }
                editor.typeKey(.delete, modifierFlags: [])
                if other.activatesPreviousSourceModeOnDelete {
                    driver.assertPreviousSourceMode(
                        for: other,
                        before: box,
                        in: editor,
                        app: app
                    )
                    if other.isTable {
                        let debug = driver.navigationDebug(in: app)
                        XCTAssertTrue(
                            debug.contains(driver.escapedDebugText(other.sourceProbe)),
                            "Expected previous table source to remain present after Delete. Debug: \(debug)",
                            file: #filePath,
                            line: #line
                        )
                        XCTAssertFalse(
                            debug.contains(driver.escapedDebugText("| engine | 108 |" + element.sourceStartProbe)),
                            "Delete at a following line must not merge the target source into the previous table row. Debug: \(debug)",
                            file: #filePath,
                            line: #line
                        )
                        driver.restoreNavigationFixture(expecting: documentBeforeDelete, in: app)
                        continue
                    }
                    driver.assertDeletedLineBreakBetweenPreviousElementAndTarget(
                        previous: other,
                        target: element,
                        in: app
                    )
                    driver.assertNoSourcePreviewVisibleAfterDelete(
                        for: other,
                        in: editor,
                        app: app
                    )
                    driver.restoreNavigationFixture(expecting: documentBeforeDelete, in: app)
                    continue
                }
                driver.assertSelectionAfterDeletingPreviousCharacter(
                    in: app,
                    from: selectionBeforeDelete,
                    targetBox: box
                )

                if element.isTable {
                    XCTAssertTrue(
                        driver.navigationDebug(in: app).contains(driver.escapedDebugText(element.sourceProbe)),
                        "Table source disappeared after Delete. Debug: \(driver.navigationDebug(in: app))"
                    )
                    driver.assertExpectedState(
                        for: element,
                        app: app,
                        editor: editor,
                        tableExpectedState: .cellSourceMode
                    )
                    driver.restoreNavigationFixture(expecting: documentBeforeDelete, in: app)
                    continue
                }

                driver.assertEditableStateIfTargetStillRendered(for: element, app: app, targetBox: box)
                driver.restoreNavigationFixture(expecting: documentBeforeDelete, in: app)
            }
        }
    }
}
