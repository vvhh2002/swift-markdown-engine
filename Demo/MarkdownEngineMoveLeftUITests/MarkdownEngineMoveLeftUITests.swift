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
                    tableExpectedState: .cellSourceMode
                )
                driver.assertSelectionStorageLocation(
                    in: app,
                    inside: box.storageRange,
                    beforeRangeEnd: true
                )
            }
        }
    }

    func testLeftArrowFromEndOfRenderedTableEntersCellSourceMode() throws {
        let element = try XCTUnwrap(MarkdownElementCase.all.first { $0.identifier == "table" })
        let app = driver.launch(arguments: ["--ui-testing-navigation-left-case=\(element.identifier)"])
        defer { app.terminate() }

        let editor = driver.waitForReady(app)
        driver.revealNavigationTarget(in: app, occurrenceIndex: 0, advancing: false)
        let box = try XCTUnwrap(
            driver.waitForNavigationTargetElementBox(element, occurrenceIndex: 0, in: app, editor: editor, position: .end),
            "Missing visible render box for \(element.title). Render boxes: \(driver.renderBoxesDebug(in: app))"
        )

        driver.clickAndAssertExpectedState(
            for: element,
            box: box,
            in: editor,
            app: app,
            position: .end,
            allowsMutatedSource: true
        )
        let tableSelectionState = try XCTUnwrap(
            driver.currentWYSIWYGStateDebug(in: app),
            "Missing WYSIWYG state after table click. Selection: \(driver.selectionDebug(in: app))"
        )
        XCTAssertEqual(
            tableSelectionState.tableLayoutGroupCount,
            1,
            "Table selection should bind toolbar/selection to the current rendered table layout. Selection: \(driver.selectionDebug(in: app))"
        )
        editor.typeKey(.leftArrow, modifierFlags: [])
        driver.assertExpectedState(
            for: element,
            app: app,
            editor: editor,
            targetBox: box,
            allowsMutatedSource: true,
            tableExpectedState: .cellSourceMode
        )
        driver.assertSelectionStorageLocation(
            in: app,
            inside: box.storageRange,
            beforeRangeEnd: true
        )
    }
}
