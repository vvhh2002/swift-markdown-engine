import XCTest

final class MarkdownEngineTableRenderUITests: XCTestCase {
    private lazy var driver = MarkdownDemoUITestDriver(testCase: self)

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testRenderedTableLayoutHandlesBreaksWrapAndLineNumberGutter() throws {
        let app = driver.launch(arguments: [
            "--ui-testing-edit-state-case=table",
            "--ui-testing-sample-fixture=table-overflow"
        ])
        defer { app.terminate() }

        let editor = driver.waitForReady(app)
        let tableBox = try XCTUnwrap(
            driver.waitForRenderBoxes(in: app, timeout: 4).first { $0.kind == "table" },
            "Missing rendered table box. Render boxes: \(driver.renderBoxesDebug(in: app))"
        )

        driver.assertRenderBoxClearsLineNumberGutter(tableBox, in: app)
        driver.assertRenderedTableScreenshotHasVisibleContent(
            tableBox,
            in: editor,
            app: app,
            keepPassingScreenshot: true
        )

        let state = try XCTUnwrap(
            driver.waitForWYSIWYGStateDebug(in: app) { state in
                state.hasRenderedTableLayout
                    && (state.tableLayoutGroupCount ?? 0) == 1
                    && state.tableDisplayMode == "renderedTable"
                    && state.cellDisplayMode == "renderedCell"
                    && (state.layoutColumnCount ?? 0) == 3
                    && (state.layoutRowCount ?? 0) == 3
                    && (state.layoutCellCount ?? 0) == 9
                    && (state.softBreakCount ?? 0) > 0
                    && (state.wrappedCellCount ?? 0) > 0
                    && (state.overflowCellCount ?? -1) == 0
            },
            "Expected rendered table layout debug for <br> and wrapping. Selection: \(driver.selectionDebug(in: app)) Render boxes: \(driver.renderBoxesDebug(in: app))"
        )

        XCTAssertEqual(state.tableDisplayMode, "renderedTable")
        XCTAssertNotEqual(state.tableLayoutID, "none")
        XCTAssertEqual(state.tableLayoutGroupCount, 1)
        XCTAssertEqual(state.layoutRowCount, 3)
        XCTAssertEqual(state.layoutCellCount, 9)
        XCTAssertEqual(state.overflowCellCount, 0)

        assertRenderedTableGeometryMatchesSingleLayout(
            in: driver.renderBoxesDebug(in: app)
        )
    }

    func testPointerTableSelectionShowsToolbarWithoutWholeTableSource() throws {
        let app = driver.launch(arguments: ["--ui-testing-edit-state-case=table"])
        defer { app.terminate() }

        let editor = driver.waitForReady(app)
        let table = try XCTUnwrap(MarkdownElementCase.all.first { $0.identifier == "table" })
        driver.revealSingleElementTarget(in: app)
        let tableBox = try XCTUnwrap(
            driver.waitForElementBox(table, in: app, timeout: 4),
            "Missing rendered table box. Render boxes: \(driver.renderBoxesDebug(in: app))"
        )

        driver.clickAndAssertExpectedState(
            for: table,
            box: tableBox,
            in: editor,
            app: app,
            position: .center,
            tableExpectedState: .structuredControls
        )

        let state = try XCTUnwrap(
            driver.currentWYSIWYGStateDebug(in: app),
            "Missing WYSIWYG table state. Selection: \(driver.selectionDebug(in: app)) Render boxes: \(driver.renderBoxesDebug(in: app))"
        )
        XCTAssertEqual(state.tableDisplayMode, "structuredEdit")
        XCTAssertEqual(state.cellDisplayMode, "renderedCell")
        XCTAssertFalse(state.editState.contains("wholeTableSourceEditing"))
        XCTAssertTrue(state.hasRenderedTableLayout)
    }

    func testLockedRowHeightOverflowMarkerIsReportedByTableBundle() throws {
        let app = driver.launch(arguments: [
            "--ui-testing-edit-state-case=table",
            "--ui-testing-sample-fixture=table-overflow",
            "--markdown-engine-rendered-table-locked-row-height=24"
        ])
        defer { app.terminate() }

        _ = driver.waitForReady(app)
        _ = try XCTUnwrap(
            driver.waitForRenderBoxes(in: app, timeout: 4).first { $0.kind == "table" },
            "Missing rendered table box. Render boxes: \(driver.renderBoxesDebug(in: app))"
        )

        driver.assertRenderedTableLockedOverflowDebug(in: app)
    }

    func testPastedStandardPipeTableRendersAsTable() throws {
        let app = driver.launch(arguments: ["--ui-testing-edit-state-case=bold"])
        defer { app.terminate() }

        let editor = driver.waitForReady(app)
        editor.click()
        editor.typeKey("a", modifierFlags: .command)
        driver.paste(
            """
            | First Header  | Second Header |
            | ------------- | ------------- |
            | Content Cell  | Content Cell  |
            | Content Cell  | Content Cell  |
            """,
            in: app
        )

        let tableBox = try XCTUnwrap(
            driver.waitForRenderBoxes(in: app, timeout: 5).first { $0.kind == "table" },
            "Missing pasted rendered table box. Selection: \(driver.selectionDebug(in: app)) Render boxes: \(driver.renderBoxesDebug(in: app))"
        )
        driver.assertRenderBoxClearsLineNumberGutter(tableBox, in: app)
        driver.assertRenderedTableScreenshotHasVisibleContent(
            tableBox,
            in: editor,
            app: app,
            keepPassingScreenshot: true
        )

        let state = try XCTUnwrap(
            driver.waitForWYSIWYGStateDebug(in: app) { state in
                state.hasRenderedTableLayout
                    && (state.tableLayoutGroupCount ?? 0) == 1
                    && state.tableDisplayMode == "renderedTable"
                    && state.cellDisplayMode == "renderedCell"
                    && (state.layoutColumnCount ?? 0) == 2
                    && (state.layoutRowCount ?? 0) == 3
                    && (state.layoutCellCount ?? 0) == 6
            },
            "Expected pasted table rendered layout debug. Selection: \(driver.selectionDebug(in: app)) Render boxes: \(driver.renderBoxesDebug(in: app))"
        )

        XCTAssertEqual(state.tableLayoutGroupCount, 1)
        XCTAssertEqual(state.layoutColumnCount, 2)
        XCTAssertEqual(state.layoutRowCount, 3)
        XCTAssertEqual(state.layoutCellCount, 6)
        XCTAssertFalse(state.editState.contains("wholeTableSourceEditing"))
    }

    func testRenderedTableInsertedInHelpFixtureDoesNotOverlapFollowingContent() throws {
        let app = driver.launch(arguments: [
            "--ui-testing-edit-state-case=table",
            "--ui-testing-sample-fixture=table-pasted-help"
        ])
        defer { app.terminate() }

        let editor = driver.waitForReady(app)
        let tableBox = try XCTUnwrap(
            driver.waitForRenderBoxes(in: app, timeout: 5).first { $0.kind == "table" },
            "Missing rendered table box in help fixture. Selection: \(driver.selectionDebug(in: app)) Render boxes: \(driver.renderBoxesDebug(in: app))"
        )
        driver.assertRenderBoxClearsLineNumberGutter(tableBox, in: app)
        driver.assertRenderedTableScreenshotHasVisibleContent(
            tableBox,
            in: editor,
            app: app,
            keepPassingScreenshot: true
        )

        let state = try XCTUnwrap(
            driver.waitForWYSIWYGStateDebug(in: app) { state in
                state.hasRenderedTableLayout
                    && (state.tableLayoutGroupCount ?? 0) == 1
                    && state.tableDisplayMode == "renderedTable"
                    && state.cellDisplayMode == "renderedCell"
                    && (state.layoutColumnCount ?? 0) == 2
                    && (state.layoutRowCount ?? 0) == 3
                    && (state.layoutCellCount ?? 0) == 6
            },
            "Expected help fixture table layout debug. Selection: \(driver.selectionDebug(in: app)) Render boxes: \(driver.renderBoxesDebug(in: app))"
        )

        XCTAssertEqual(state.layoutRowCount, 3)
        XCTAssertEqual(state.layoutCellCount, 6)
        XCTAssertLessThan(
            tableBox.usableTextRect.height,
            editor.frame.height * 0.35,
            "Rendered table should reserve its own compact block and not stretch across following help content. Box: \(tableBox) Render boxes: \(driver.renderBoxesDebug(in: app))"
        )
        XCTAssertFalse(state.editState.contains("wholeTableSourceEditing"))
    }

    func testLeftArrowFromRenderedTableUsesCellSourceMode() throws {
        let app = driver.launch(arguments: ["--ui-testing-navigation-left-case=table"])
        defer { app.terminate() }

        let editor = driver.waitForReady(app)
        let table = try XCTUnwrap(MarkdownElementCase.all.first { $0.identifier == "table" })
        driver.revealNavigationTarget(in: app, occurrenceIndex: 0, advancing: false)
        let tableBox = try XCTUnwrap(
            driver.waitForNavigationTargetElementBox(table, occurrenceIndex: 0, in: app, editor: editor, position: .end),
            "Missing navigation table box. Render boxes: \(driver.renderBoxesDebug(in: app))"
        )

        driver.clickAndAssertExpectedState(
            for: table,
            box: tableBox,
            in: editor,
            app: app,
            position: .end,
            allowsMutatedSource: true,
            tableExpectedState: .structuredControls
        )
        editor.typeKey(.leftArrow, modifierFlags: [])

        driver.assertExpectedState(
            for: table,
            app: app,
            editor: editor,
            targetBox: tableBox,
            allowsMutatedSource: true,
            tableExpectedState: .cellSourceMode
        )
        let state = try XCTUnwrap(
            driver.currentWYSIWYGStateDebug(in: app),
            "Missing WYSIWYG state after table left arrow. Selection: \(driver.selectionDebug(in: app)) Render boxes: \(driver.renderBoxesDebug(in: app))"
        )
        XCTAssertFalse(state.editState.contains("wholeTableSourceEditing"))
        XCTAssertTrue(state.hasRenderedTableLayout)
    }
}

private struct RenderedTableUICellGeometry {
    let rowKey: Int
    let column: Int
    let rowRect: CGRect
    let frame: CGRect
    let used: CGRect
    let softBreak: Bool
    let lineFragments: Int
}

private func assertRenderedTableGeometryMatchesSingleLayout(
    in debug: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    let cells = debug
        .components(separatedBy: .newlines)
        .compactMap(RenderedTableUICellGeometry.init(debugLine:))
    XCTAssertEqual(cells.count, 9, "Expected 9 table cell geometry lines. Debug: \(debug)", file: file, line: line)

    let rows = Dictionary(grouping: cells, by: \.rowKey)
    XCTAssertEqual(rows.count, 3, "Expected one rendered layout group with 3 source rows. Debug: \(debug)", file: file, line: line)

    let sortedRows = rows.values
        .map { $0.sorted { $0.column < $1.column } }
        .sorted { ($0.first?.rowRect.minY ?? 0) < ($1.first?.rowRect.minY ?? 0) }
    guard let firstRow = sortedRows.first, firstRow.count == 3 else {
        XCTFail("Missing first table row geometry. Debug: \(debug)", file: file, line: line)
        return
    }

    for row in sortedRows {
        XCTAssertEqual(row.count, 3, "Each rendered row should expose 3 cells. Row: \(row) Debug: \(debug)", file: file, line: line)
        for (index, cell) in row.enumerated() {
            XCTAssertEqual(cell.column, index, "Cells should be column ordered. Row: \(row)", file: file, line: line)
            XCTAssertEqual(cell.frame.minX, firstRow[index].frame.minX, accuracy: 1.0, "Column \(index) x should be identical across rows. Debug: \(debug)", file: file, line: line)
            XCTAssertEqual(cell.frame.width, firstRow[index].frame.width, accuracy: 1.0, "Column \(index) width should be identical across rows. Debug: \(debug)", file: file, line: line)
        }
    }

    let softBreakCells = cells.filter(\.softBreak)
    XCTAssertEqual(softBreakCells.count, 1, "Expected exactly one <br> soft-break cell. Debug: \(debug)", file: file, line: line)
    guard let softBreakCell = softBreakCells.first else { return }
    XCTAssertGreaterThanOrEqual(softBreakCell.lineFragments, 2, "<br> cell should expose at least two line fragments. Debug: \(debug)", file: file, line: line)
    XCTAssertGreaterThanOrEqual(softBreakCell.used.minY, softBreakCell.rowRect.minY - 1, "<br> cell text should stay inside its source row. Debug: \(debug)", file: file, line: line)
    XCTAssertLessThanOrEqual(softBreakCell.used.maxY, softBreakCell.rowRect.maxY + 1, "<br> cell text should stay inside its source row. Debug: \(debug)", file: file, line: line)
}

private extension RenderedTableUICellGeometry {
    init?(debugLine: String) {
        guard debugLine.hasPrefix("row="),
              let rowKey = Self.intField("row", in: debugLine),
              let column = Self.intField("cell", in: debugLine),
              let rowRect = Self.rectField("rect", in: debugLine),
              let frame = Self.rectField("frame", in: debugLine),
              let used = Self.rectField("used", in: debugLine),
              let softBreak = Self.intField("softBreak", in: debugLine),
              let lineFragments = Self.intField("lineFragments", in: debugLine) else {
            return nil
        }
        self.rowKey = rowKey
        self.column = column
        self.rowRect = rowRect
        self.frame = frame
        self.used = used
        self.softBreak = softBreak != 0
        self.lineFragments = lineFragments
    }

    static func intField(_ name: String, in line: String) -> Int? {
        guard let value = field(name, in: line) else { return nil }
        return Int(value)
    }

    static func rectField(_ name: String, in line: String) -> CGRect? {
        guard let value = field(name, in: line) else { return nil }
        let parts = value.split(separator: ",").compactMap { Double($0) }
        guard parts.count == 4 else { return nil }
        return CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
    }

    static func field(_ name: String, in line: String) -> String? {
        let prefix = "\(name)="
        guard let start = line.range(of: prefix) else { return nil }
        let remainder = line[start.upperBound...]
        let semicolonEnd = remainder.firstIndex(of: ";")
        let spaceEnd = remainder.firstIndex(of: " ")
        let end = [semicolonEnd, spaceEnd]
            .compactMap { $0 }
            .min() ?? remainder.endIndex
        return String(remainder[..<end])
    }
}
