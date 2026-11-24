//
//  MarkdownTableEditingRules.swift
//  MarkdownEngineCore
//
//  Platform-neutral editing behavior for GFM tables.
//

import Foundation

public enum MarkdownTableEditCommand: String, Sendable, Equatable, Hashable, CaseIterable {
    case insertTable
    case showSource
    case insertRowAbove
    case insertRowBelow
    case deleteRow
    case insertColumnBefore
    case insertColumnAfter
    case deleteColumn
    case resizeTable
    case moveRowUp
    case moveRowDown
    case moveColumnLeft
    case moveColumnRight
    case alignColumnNone
    case alignColumnLeft
    case alignColumnCenter
    case alignColumnRight

    public static let notificationUserInfoKey = "command"

    public init?(userInfoValue value: Any?) {
        if let command = value as? MarkdownTableEditCommand {
            self = command
            return
        }
        guard let rawValue = value as? String,
              let command = MarkdownTableEditCommand(rawValue: rawValue) else {
            return nil
        }
        self = command
    }
}

public struct MarkdownTableEditAvailability: Sendable, Equatable {
    public static let notificationUserInfoKey = "tableEditAvailability"
    public static let availableCommandsUserInfoKey = "availableCommands"
    public static let isInTableUserInfoKey = "isInTable"
    public static let currentColumnAlignmentUserInfoKey = "currentColumnAlignment"

    public let availableCommands: Set<MarkdownTableEditCommand>
    public let currentColumnAlignment: MarkdownTableAlignment?

    public var isInTable: Bool {
        !availableCommands.isEmpty
    }

    public var availableCommandRawValues: [String] {
        MarkdownTableEditCommand.allCases
            .filter { availableCommands.contains($0) }
            .map(\.rawValue)
    }

    public var currentColumnAlignmentRawValue: String? {
        currentColumnAlignment?.rawValue
    }

    public init(
        availableCommands: Set<MarkdownTableEditCommand>,
        currentColumnAlignment: MarkdownTableAlignment? = nil
    ) {
        self.availableCommands = availableCommands
        self.currentColumnAlignment = currentColumnAlignment
    }

    public func canApply(_ command: MarkdownTableEditCommand) -> Bool {
        availableCommands.contains(command)
    }

    public static let none = MarkdownTableEditAvailability(availableCommands: [])
}

public struct MarkdownTableEditContext: Sendable, Equatable {
    public let tableRange: NSRange
    public let headerRange: NSRange
    public let delimiterRange: NSRange
    public let columnCount: Int
    public let bodyRowCount: Int
    public let selectedRowIndex: Int
    public let selectedColumnIndex: Int
    public let currentColumnAlignment: MarkdownTableAlignment
    public let availability: MarkdownTableEditAvailability

    public init(
        tableRange: NSRange,
        headerRange: NSRange,
        delimiterRange: NSRange,
        columnCount: Int,
        bodyRowCount: Int,
        selectedRowIndex: Int,
        selectedColumnIndex: Int,
        currentColumnAlignment: MarkdownTableAlignment,
        availability: MarkdownTableEditAvailability
    ) {
        self.tableRange = tableRange
        self.headerRange = headerRange
        self.delimiterRange = delimiterRange
        self.columnCount = columnCount
        self.bodyRowCount = bodyRowCount
        self.selectedRowIndex = selectedRowIndex
        self.selectedColumnIndex = selectedColumnIndex
        self.currentColumnAlignment = currentColumnAlignment
        self.availability = availability
    }
}

public enum MarkdownTableEditingRules {
    public static let columnCountUserInfoKey = "columnCount"
    public static let bodyRowCountUserInfoKey = "bodyRowCount"

    public static func availability(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTableEditAvailability {
        availability(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func availability(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownTableEditAvailability {
        let nsText = document.text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(in: document, selectedRange: selectedRange) else {
            return .none
        }

        let columnCount = max(
            located.structure.columns.count,
            located.flattenedCells.map(\.columnIndex).max().map { $0 + 1 } ?? 0
        )
        var commands: Set<MarkdownTableEditCommand> = [
            .insertRowAbove,
            .insertRowBelow,
            .insertColumnBefore,
            .insertColumnAfter,
            .showSource,
            .resizeTable,
            .alignColumnNone,
            .alignColumnLeft,
            .alignColumnCenter,
            .alignColumnRight
        ]
        if located.cell.rowIndex > 0 {
            commands.insert(.deleteRow)
        }
        if columnCount > 1 {
            commands.insert(.deleteColumn)
            if located.cell.columnIndex > 0 {
                commands.insert(.moveColumnLeft)
            }
            if located.cell.columnIndex < columnCount - 1 {
                commands.insert(.moveColumnRight)
            }
        }
        if located.cell.rowIndex > 1 {
            commands.insert(.moveRowUp)
        }
        if located.cell.rowIndex > 0,
           located.cell.rowIndex < located.structure.rows.count - 1 {
            commands.insert(.moveRowDown)
        }
        let alignment = located.structure.columns
            .first { $0.index == located.cell.columnIndex }?
            .alignment ?? .none
        return MarkdownTableEditAvailability(
            availableCommands: commands,
            currentColumnAlignment: alignment
        )
    }

    public static func edit(
        for text: String,
        selectedRange: NSRange,
        command: MarkdownTableEditCommand
    ) -> MarkdownTextEdit? {
        edit(for: text, selectedRange: selectedRange, command: command, userInfo: nil)
    }

    public static func edit(
        for text: String,
        selectedRange: NSRange,
        command: MarkdownTableEditCommand,
        userInfo: [AnyHashable: Any]?
    ) -> MarkdownTextEdit? {
        switch command {
        case .insertTable:
            return insertTableEdit(for: text, selectedRange: selectedRange)
        case .showSource:
            return nil
        case .insertRowAbove:
            return insertRowAboveEdit(for: text, selectedRange: selectedRange)
        case .insertRowBelow:
            return insertRowBelowEdit(for: text, selectedRange: selectedRange)
        case .deleteRow:
            return deleteRowEdit(for: text, selectedRange: selectedRange)
        case .insertColumnBefore:
            return insertColumnBeforeEdit(for: text, selectedRange: selectedRange)
        case .insertColumnAfter:
            return insertColumnAfterEdit(for: text, selectedRange: selectedRange)
        case .deleteColumn:
            return deleteColumnEdit(for: text, selectedRange: selectedRange)
        case .resizeTable:
            guard let columnCount = integerUserInfoValue(userInfo?[columnCountUserInfoKey]),
                  let bodyRowCount = integerUserInfoValue(userInfo?[bodyRowCountUserInfoKey]) else {
                return nil
            }
            return resizeTableEdit(
                for: text,
                selectedRange: selectedRange,
                columnCount: columnCount,
                bodyRowCount: bodyRowCount
            )
        case .moveRowUp:
            return moveRowUpEdit(for: text, selectedRange: selectedRange)
        case .moveRowDown:
            return moveRowDownEdit(for: text, selectedRange: selectedRange)
        case .moveColumnLeft:
            return moveColumnLeftEdit(for: text, selectedRange: selectedRange)
        case .moveColumnRight:
            return moveColumnRightEdit(for: text, selectedRange: selectedRange)
        case .alignColumnNone:
            return setColumnAlignmentEdit(for: text, selectedRange: selectedRange, alignment: .none)
        case .alignColumnLeft:
            return setColumnAlignmentEdit(for: text, selectedRange: selectedRange, alignment: .left)
        case .alignColumnCenter:
            return setColumnAlignmentEdit(for: text, selectedRange: selectedRange, alignment: .center)
        case .alignColumnRight:
            return setColumnAlignmentEdit(for: text, selectedRange: selectedRange, alignment: .right)
        }
    }

    public static func edit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange,
        command: MarkdownTableEditCommand
    ) -> MarkdownTextEdit? {
        edit(in: document, selectedRange: selectedRange, command: command, userInfo: nil)
    }

    public static func edit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange,
        command: MarkdownTableEditCommand,
        userInfo: [AnyHashable: Any]?
    ) -> MarkdownTextEdit? {
        switch command {
        case .insertTable:
            return insertTableEdit(for: document.text, selectedRange: selectedRange)
        case .showSource:
            return nil
        case .insertRowAbove:
            return insertRowAboveEdit(in: document, selectedRange: selectedRange)
        case .insertRowBelow:
            return insertRowBelowEdit(in: document, selectedRange: selectedRange)
        case .deleteRow:
            return deleteRowEdit(in: document, selectedRange: selectedRange)
        case .insertColumnBefore:
            return insertColumnBeforeEdit(in: document, selectedRange: selectedRange)
        case .insertColumnAfter:
            return insertColumnAfterEdit(in: document, selectedRange: selectedRange)
        case .deleteColumn:
            return deleteColumnEdit(in: document, selectedRange: selectedRange)
        case .resizeTable:
            guard let columnCount = integerUserInfoValue(userInfo?[columnCountUserInfoKey]),
                  let bodyRowCount = integerUserInfoValue(userInfo?[bodyRowCountUserInfoKey]) else {
                return nil
            }
            return resizeTableEdit(
                in: document,
                selectedRange: selectedRange,
                columnCount: columnCount,
                bodyRowCount: bodyRowCount
            )
        case .moveRowUp:
            return moveRowEdit(in: document, selectedRange: selectedRange, offset: -1)
        case .moveRowDown:
            return moveRowEdit(in: document, selectedRange: selectedRange, offset: 1)
        case .moveColumnLeft:
            return moveColumnEdit(in: document, selectedRange: selectedRange, offset: -1)
        case .moveColumnRight:
            return moveColumnEdit(in: document, selectedRange: selectedRange, offset: 1)
        case .alignColumnNone:
            return setColumnAlignmentEdit(in: document, selectedRange: selectedRange, alignment: .none)
        case .alignColumnLeft:
            return setColumnAlignmentEdit(in: document, selectedRange: selectedRange, alignment: .left)
        case .alignColumnCenter:
            return setColumnAlignmentEdit(in: document, selectedRange: selectedRange, alignment: .center)
        case .alignColumnRight:
            return setColumnAlignmentEdit(in: document, selectedRange: selectedRange, alignment: .right)
        }
    }

    public static func context(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTableEditContext? {
        context(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func context(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownTableEditContext? {
        guard let located = locatedCell(in: document, selectedRange: selectedRange) else {
            return nil
        }
        let columnCount = max(
            located.structure.columns.count,
            located.flattenedCells.map(\.columnIndex).max().map { $0 + 1 } ?? 0
        )
        let alignment = located.structure.columns
            .first { $0.index == located.cell.columnIndex }?
            .alignment ?? .none
        return MarkdownTableEditContext(
            tableRange: located.structure.range,
            headerRange: located.structure.headerRange,
            delimiterRange: located.structure.delimiterRange,
            columnCount: columnCount,
            bodyRowCount: located.structure.rows.filter { $0.index > 0 }.count,
            selectedRowIndex: located.cell.rowIndex,
            selectedColumnIndex: located.cell.columnIndex,
            currentColumnAlignment: alignment,
            availability: availability(in: document, selectedRange: selectedRange)
        )
    }

    private static func integerUserInfoValue(_ value: Any?) -> Int? {
        if let value = value as? Int {
            return value
        }
        if let value = value as? NSNumber {
            return value.intValue
        }
        if let value = value as? String {
            return Int(value)
        }
        return nil
    }

    public static func insertTableEdit(
        for text: String,
        selectedRange: NSRange,
        columnCount: Int = 3,
        bodyRowCount: Int = 1
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.length >= 0,
              selectedRange.location <= nsText.length,
              NSMaxRange(selectedRange) <= nsText.length else {
            return nil
        }

        let columnCount = max(2, columnCount)
        let bodyRowCount = max(1, bodyRowCount)
        let headers = (1...columnCount).map { "Column \($0)" }
        let headerLine = "| " + headers.joined(separator: " | ") + " |"
        let delimiterLine = "| " + Array(repeating: "---", count: columnCount).joined(separator: " | ") + " |"
        let bodyLine = "| " + Array(repeating: "", count: columnCount).joined(separator: " | ") + " |"
        let table = ([headerLine, delimiterLine] + Array(repeating: bodyLine, count: bodyRowCount)).joined(separator: "\n")

        let prefix = needsLeadingBlockSeparator(in: nsText, at: selectedRange.location) ? "\n" : ""
        let suffix = needsTrailingBlockSeparator(in: nsText, after: NSMaxRange(selectedRange)) ? "\n" : ""
        let replacement = prefix + table + suffix
        let selection = NSRange(
            location: selectedRange.location + (prefix as NSString).length + 2,
            length: ("Column 1" as NSString).length
        )

        return MarkdownTextEdit(
            range: selectedRange,
            replacement: replacement,
            selectedRange: selection
        )
    }

    public static func completeTableHeaderEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.length == 0,
              selectedRange.location <= nsText.length else {
            return nil
        }

        let lineContentRange = contentLineRange(in: nsText, containing: selectedRange.location)
        guard selectedRange.location == NSMaxRange(lineContentRange),
              lineContentRange.length > 0 else {
            return nil
        }
        let line = nsText.substring(with: lineContentRange)
        guard let headers = tableRowCells(in: line),
              !headers.isEmpty,
              headers.contains(where: { !$0.isEmpty }),
              !cellsAreDelimiterRow(headers),
              !nextLineIsDelimiter(after: lineContentRange, in: nsText, columnCount: headers.count) else {
            return nil
        }

        let delimiter = delimiterRow(for: Array(repeating: .none, count: headers.count))
        let body = emptyBodyRow(columnCount: headers.count)
        let replacement = "\n\(delimiter)\n\(body)"
        let insertionLocation = selectedRange.location
        let bodyContentOffset = ("\n\(delimiter)\n| " as NSString).length
        return MarkdownTextEdit(
            range: NSRange(location: insertionLocation, length: 0),
            replacement: replacement,
            selectedRange: NSRange(
                location: insertionLocation + bodyContentOffset,
                length: 0
            )
        )
    }

    private static func contentLineRange(in text: NSString, containing location: Int) -> NSRange {
        let clampedLocation = max(0, min(location, text.length))
        let lineRange = text.lineRange(for: NSRange(location: clampedLocation, length: 0))
        var length = lineRange.length
        while length > 0 {
            let character = text.character(at: lineRange.location + length - 1)
            guard isLineEnding(character) else { break }
            length -= 1
        }
        return NSRange(location: lineRange.location, length: length)
    }

    private static func tableRowCells(in line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }

        var source = trimmed
        if source.first == "|" {
            source.removeFirst()
        }
        if source.last == "|" {
            source.removeLast()
        }

        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in source {
            if character == "|" && !escaped {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
            escaped = character == "\\" && !escaped
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))

        return cells.isEmpty ? nil : cells
    }

    private static func cellsAreDelimiterRow(_ cells: [String]) -> Bool {
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let compact = cell.replacingOccurrences(of: " ", with: "")
            guard compact.contains("---"),
                  compact.allSatisfy({ $0 == "-" || $0 == ":" }) else {
                return false
            }
            let marker = compact.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            return marker.count >= 3 && marker.allSatisfy { $0 == "-" }
        }
    }

    private static func nextLineIsDelimiter(
        after lineContentRange: NSRange,
        in text: NSString,
        columnCount: Int
    ) -> Bool {
        var nextLocation = NSMaxRange(lineContentRange)
        while nextLocation < text.length {
            let character = text.character(at: nextLocation)
            guard isLineEnding(character) else { break }
            nextLocation += 1
            if character == 13,
               nextLocation < text.length,
               text.character(at: nextLocation) == 10 {
                nextLocation += 1
            }
        }
        guard nextLocation < text.length else { return false }

        let nextLineRange = contentLineRange(in: text, containing: nextLocation)
        let nextLine = text.substring(with: nextLineRange)
        guard let cells = tableRowCells(in: nextLine),
              cells.count == columnCount else {
            return false
        }
        return cellsAreDelimiterRow(cells)
    }

    public static func nextCellEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        cellNavigationEdit(for: text, selectedRange: selectedRange, direction: .forward)
    }

    public static func previousCellEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        cellNavigationEdit(for: text, selectedRange: selectedRange, direction: .backward)
    }

    public static func insertRowBelowEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        insertRowBelowEdit(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func insertCellSoftBreakEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange),
              selection(selectedRange, isInside: located.cell) else {
            return nil
        }
        return MarkdownTextEdit(
            range: selectedRange,
            replacement: "<br>",
            selectedRange: NSRange(location: selectedRange.location + 4, length: 0)
        )
    }

    public static func insertRowAboveEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        insertRowAboveEdit(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func deleteRowEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        deleteRowEdit(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func insertColumnAfterEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        insertColumnAfterEdit(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func insertColumnBeforeEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        insertColumnBeforeEdit(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func deleteColumnEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        deleteColumnEdit(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    public static func setColumnAlignmentEdit(
        for text: String,
        selectedRange: NSRange,
        alignment: MarkdownTableAlignment
    ) -> MarkdownTextEdit? {
        setColumnAlignmentEdit(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange,
            alignment: alignment
        )
    }

    public static func resizeTableEdit(
        for text: String,
        selectedRange: NSRange,
        columnCount: Int,
        bodyRowCount: Int
    ) -> MarkdownTextEdit? {
        resizeTableEdit(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange,
            columnCount: columnCount,
            bodyRowCount: bodyRowCount
        )
    }

    public static func moveRowUpEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        moveRowEdit(for: text, selectedRange: selectedRange, offset: -1)
    }

    public static func moveRowDownEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        moveRowEdit(for: text, selectedRange: selectedRange, offset: 1)
    }

    public static func moveColumnLeftEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        moveColumnEdit(for: text, selectedRange: selectedRange, offset: -1)
    }

    public static func moveColumnRightEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        moveColumnEdit(for: text, selectedRange: selectedRange, offset: 1)
    }

    private static func insertRowBelowEdit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        guard let input = tableEditInput(in: document, selectedRange: selectedRange),
              let row = input.located.structure.rows.first(where: { $0.index == input.located.cell.rowIndex }) else {
            return nil
        }

        let insertionLocation = input.located.cell.rowIndex == 0
            ? NSMaxRange(input.located.structure.delimiterRange)
            : NSMaxRange(row.range)
        return appendRowEdit(
            after: input.located.structure,
            at: insertionLocation,
            selectedColumn: input.located.cell.columnIndex
        )
    }

    private static func insertRowAboveEdit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        guard let input = tableEditInput(in: document, selectedRange: selectedRange),
              let row = input.located.structure.rows.first(where: { $0.index == input.located.cell.rowIndex }) else {
            return nil
        }

        if input.located.cell.rowIndex == 0 {
            return appendRowEdit(
                after: input.located.structure,
                at: NSMaxRange(input.located.structure.delimiterRange),
                selectedColumn: input.located.cell.columnIndex
            )
        }

        return prependRowEdit(
            before: row,
            in: input.located.structure,
            selectedColumn: input.located.cell.columnIndex
        )
    }

    private static func deleteRowEdit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        guard let input = tableEditInput(in: document, selectedRange: selectedRange),
              input.located.cell.rowIndex > 0,
              let row = input.located.structure.rows.first(where: { $0.index == input.located.cell.rowIndex }) else {
            return nil
        }

        let deletionRange = rowDeletionRange(for: row, in: input.nsText)
        return MarkdownTextEdit(
            range: deletionRange,
            replacement: "",
            selectedRange: selectedCellAfterDeleting(
                row: row,
                column: input.located.cell.columnIndex,
                structure: input.located.structure,
                deletionRange: deletionRange
            )
        )
    }

    private static func insertColumnAfterEdit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        guard let input = tableEditInput(in: document, selectedRange: selectedRange) else {
            return nil
        }

        let rendered = renderTable(
            input.located.structure,
            in: input.nsText,
            operation: .insertColumn(at: input.located.cell.columnIndex + 1)
        )
        let selectedColumn = min(input.located.cell.columnIndex + 1, rendered.columnCount - 1)
        let selectedRange = rendered.absoluteContentRange(
            row: input.located.cell.rowIndex,
            column: selectedColumn,
            tableLocation: input.located.structure.range.location
        ) ?? NSRange(location: input.located.structure.range.location, length: 0)

        return MarkdownTextEdit(
            range: input.located.structure.range,
            replacement: rendered.text,
            selectedRange: selectedRange
        )
    }

    private static func insertColumnBeforeEdit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        guard let input = tableEditInput(in: document, selectedRange: selectedRange) else {
            return nil
        }

        let rendered = renderTable(
            input.located.structure,
            in: input.nsText,
            operation: .insertColumn(at: input.located.cell.columnIndex)
        )
        let selectedRange = rendered.absoluteContentRange(
            row: input.located.cell.rowIndex,
            column: input.located.cell.columnIndex,
            tableLocation: input.located.structure.range.location
        ) ?? NSRange(location: input.located.structure.range.location, length: 0)

        return MarkdownTextEdit(
            range: input.located.structure.range,
            replacement: rendered.text,
            selectedRange: selectedRange
        )
    }

    private static func deleteColumnEdit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        guard let input = tableEditInput(in: document, selectedRange: selectedRange) else {
            return nil
        }

        let columnCount = max(
            input.located.structure.columns.count,
            input.located.flattenedCells.map(\.columnIndex).max().map { $0 + 1 } ?? 0
        )
        guard columnCount > 1 else { return nil }

        let rendered = renderTable(
            input.located.structure,
            in: input.nsText,
            operation: .deleteColumn(input.located.cell.columnIndex)
        )
        let selectedColumn = min(input.located.cell.columnIndex, rendered.columnCount - 1)
        let selectedRange = rendered.absoluteContentRange(
            row: input.located.cell.rowIndex,
            column: selectedColumn,
            tableLocation: input.located.structure.range.location
        ) ?? NSRange(location: input.located.structure.range.location, length: 0)

        return MarkdownTextEdit(
            range: input.located.structure.range,
            replacement: rendered.text,
            selectedRange: selectedRange
        )
    }

    private static func setColumnAlignmentEdit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange,
        alignment: MarkdownTableAlignment
    ) -> MarkdownTextEdit? {
        guard let input = tableEditInput(in: document, selectedRange: selectedRange) else {
            return nil
        }

        let rendered = renderTable(
            input.located.structure,
            in: input.nsText,
            operation: .setAlignment(column: input.located.cell.columnIndex, alignment: alignment)
        )
        let selectedRange = rendered.absoluteContentRange(
            row: input.located.cell.rowIndex,
            column: input.located.cell.columnIndex,
            tableLocation: input.located.structure.range.location
        ) ?? NSRange(location: input.located.structure.range.location, length: 0)

        return MarkdownTextEdit(
            range: input.located.structure.range,
            replacement: rendered.text,
            selectedRange: selectedRange
        )
    }

    private static func resizeTableEdit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange,
        columnCount: Int,
        bodyRowCount: Int
    ) -> MarkdownTextEdit? {
        guard let input = tableEditInput(in: document, selectedRange: selectedRange) else {
            return nil
        }

        let columnCount = max(1, columnCount)
        let bodyRowCount = max(1, bodyRowCount)
        let rendered = renderTable(
            input.located.structure,
            in: input.nsText,
            operation: .resize(columnCount: columnCount, bodyRowCount: bodyRowCount)
        )
        let selectedRow = min(input.located.cell.rowIndex, bodyRowCount)
        let selectedColumn = min(input.located.cell.columnIndex, columnCount - 1)
        let selectedRange = rendered.absoluteContentRange(
            row: selectedRow,
            column: selectedColumn,
            tableLocation: input.located.structure.range.location
        ) ?? NSRange(location: input.located.structure.range.location, length: 0)

        return MarkdownTextEdit(
            range: input.located.structure.range,
            replacement: rendered.text,
            selectedRange: selectedRange
        )
    }

    public static func deleteEmptyRowEdit(
        for text: String,
        selectedRange: NSRange
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange),
              located.cell.rowIndex > 0,
              let row = located.structure.rows.first(where: { $0.index == located.cell.rowIndex }),
              row.cells.allSatisfy({ $0.contentRange.length == 0 }) else {
            return nil
        }

        let deletionRange = rowDeletionRange(for: row, in: nsText)
        return MarkdownTextEdit(
            range: deletionRange,
            replacement: "",
            selectedRange: selectedCellAfterDeleting(
                row: row,
                column: located.cell.columnIndex,
                structure: located.structure,
                deletionRange: deletionRange
            )
        )
    }

    private enum NavigationDirection {
        case forward
        case backward
    }

    private enum ColumnOperation {
        case insertColumn(at: Int)
        case deleteColumn(Int)
        case setAlignment(column: Int, alignment: MarkdownTableAlignment)
        case resize(columnCount: Int, bodyRowCount: Int)
        case moveRow(from: Int, to: Int)
        case moveColumn(from: Int, to: Int)
    }

    private struct LocatedCell {
        let cell: MarkdownTableCell
        let flattenedIndex: Int
        let flattenedCells: [MarkdownTableCell]
        let structure: MarkdownTableStructure
    }

    private struct CellKey: Hashable {
        let row: Int
        let column: Int
    }

    private struct RenderedTable {
        let text: String
        let columnCount: Int
        let contentRanges: [CellKey: NSRange]

        func absoluteContentRange(row: Int, column: Int, tableLocation: Int) -> NSRange? {
            guard let range = contentRanges[CellKey(row: row, column: column)] else { return nil }
            return NSRange(location: tableLocation + range.location, length: range.length)
        }
    }

    private struct RowContent {
        let index: Int
        var cells: [String]
    }

    private static func cellNavigationEdit(
        for text: String,
        selectedRange: NSRange,
        direction: NavigationDirection
    ) -> MarkdownTextEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(for: text, selectedRange: selectedRange) else {
            return nil
        }

        let targetIndex: Int
        switch direction {
        case .forward:
            targetIndex = located.flattenedIndex + 1
        case .backward:
            targetIndex = located.flattenedIndex - 1
        }

        guard targetIndex >= 0,
              targetIndex < located.flattenedCells.count else {
            if direction == .forward,
               targetIndex == located.flattenedCells.count {
                return appendRowEdit(
                    after: located.structure,
                    at: nil,
                    selectedColumn: 0
                )
            }
            return nil
        }

        return MarkdownTextEdit(
            range: NSRange(location: selectedRange.location, length: 0),
            replacement: "",
            selectedRange: located.flattenedCells[targetIndex].contentRange
        )
    }

    private static func locatedCell(for text: String, selectedRange: NSRange) -> LocatedCell? {
        locatedCell(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange
        )
    }

    private static func tableEditInput(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> (nsText: NSString, located: LocatedCell)? {
        let nsText = document.text as NSString
        guard selectedRange.location >= 0,
              selectedRange.location <= nsText.length,
              selectedRange.length >= 0,
              NSMaxRange(selectedRange) <= nsText.length,
              let located = locatedCell(in: document, selectedRange: selectedRange) else {
            return nil
        }
        return (nsText, located)
    }

    private static func locatedCell(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange
    ) -> LocatedCell? {
        locatedCell(
            markup: document.markup,
            selectedRange: selectedRange
        )
    }

    private static func locatedCell(
        markup: MarkdownMarkupNode,
        selectedRange: NSRange
    ) -> LocatedCell? {
        var fallback: LocatedCell?
        for node in markup.descendants(includingSelf: true) {
            guard let structure = tableStructure(from: node) else {
                continue
            }
            let cells = structure.rows.flatMap(\.cells)
            if let index = cells.firstIndex(where: { selection(selectedRange, isInside: $0) }) {
                return LocatedCell(cell: cells[index], flattenedIndex: index, flattenedCells: cells, structure: structure)
            }
            guard fallback == nil,
                  selection(selectedRange, intersects: structure.range),
                  let nearest = nearestCellIndex(to: selectedRange, in: cells) else {
                continue
            }
            fallback = LocatedCell(
                cell: cells[nearest],
                flattenedIndex: nearest,
                flattenedCells: cells,
                structure: structure
            )
        }
        return fallback
    }

    private static func moveRowEdit(
        for text: String,
        selectedRange: NSRange,
        offset: Int
    ) -> MarkdownTextEdit? {
        moveRowEdit(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange,
            offset: offset
        )
    }

    private static func moveRowEdit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange,
        offset: Int
    ) -> MarkdownTextEdit? {
        guard let input = tableEditInput(in: document, selectedRange: selectedRange) else {
            return nil
        }

        let sourceRow = input.located.cell.rowIndex
        let targetRow = sourceRow + offset
        guard sourceRow > 0,
              targetRow > 0,
              targetRow < input.located.structure.rows.count else {
            return nil
        }

        let rendered = renderTable(
            input.located.structure,
            in: input.nsText,
            operation: .moveRow(from: sourceRow, to: targetRow)
        )
        let selectedRange = rendered.absoluteContentRange(
            row: sourceRow,
            column: input.located.cell.columnIndex,
            tableLocation: input.located.structure.range.location
        ) ?? NSRange(location: input.located.structure.range.location, length: 0)

        return MarkdownTextEdit(
            range: input.located.structure.range,
            replacement: rendered.text,
            selectedRange: selectedRange
        )
    }

    private static func moveColumnEdit(
        for text: String,
        selectedRange: NSRange,
        offset: Int
    ) -> MarkdownTextEdit? {
        moveColumnEdit(
            in: MarkdownParsedDocument.parse(text),
            selectedRange: selectedRange,
            offset: offset
        )
    }

    private static func moveColumnEdit(
        in document: MarkdownParsedDocument,
        selectedRange: NSRange,
        offset: Int
    ) -> MarkdownTextEdit? {
        guard let input = tableEditInput(in: document, selectedRange: selectedRange) else {
            return nil
        }

        let columnCount = max(
            input.located.structure.columns.count,
            input.located.flattenedCells.map(\.columnIndex).max().map { $0 + 1 } ?? 0
        )
        let sourceColumn = input.located.cell.columnIndex
        let targetColumn = sourceColumn + offset
        guard columnCount > 1,
              sourceColumn >= 0,
              sourceColumn < columnCount,
              targetColumn >= 0,
              targetColumn < columnCount else {
            return nil
        }

        let rendered = renderTable(
            input.located.structure,
            in: input.nsText,
            operation: .moveColumn(from: sourceColumn, to: targetColumn)
        )
        let selectedRange = rendered.absoluteContentRange(
            row: input.located.cell.rowIndex,
            column: targetColumn,
            tableLocation: input.located.structure.range.location
        ) ?? NSRange(location: input.located.structure.range.location, length: 0)

        return MarkdownTextEdit(
            range: input.located.structure.range,
            replacement: rendered.text,
            selectedRange: selectedRange
        )
    }

    private static func tableStructure(from node: MarkdownMarkupNode) -> MarkdownTableStructure? {
        guard case .table(let columns) = node.kind,
              let delimiterRange = node.markerRanges.first else {
            return nil
        }

        let rows = node.descendants()
            .compactMap(tableRow(from:))
            .sorted { lhs, rhs in lhs.index < rhs.index }
        guard let header = rows.first(where: { $0.index == 0 }) else {
            return nil
        }

        return MarkdownTableStructure(
            range: node.range,
            headerRange: header.range,
            delimiterRange: delimiterRange,
            bodyRanges: rows.filter { $0.index > 0 }.map(\.range),
            rows: rows,
            columns: columns
        )
    }

    private static func tableRow(from node: MarkdownMarkupNode) -> MarkdownTableRow? {
        guard case .tableRow(let index) = node.kind else { return nil }
        let cells = node.children
            .compactMap(tableCell(from:))
            .sorted { lhs, rhs in lhs.columnIndex < rhs.columnIndex }
        return MarkdownTableRow(index: index, range: node.range, cells: cells)
    }

    private static func tableCell(from node: MarkdownMarkupNode) -> MarkdownTableCell? {
        guard case .tableCell(let row, let column, _) = node.kind,
              let contentRange = node.contentRange else {
            return nil
        }
        return MarkdownTableCell(
            rowIndex: row,
            columnIndex: column,
            range: node.range,
            contentRange: contentRange
        )
    }

    private static func renderTable(
        _ structure: MarkdownTableStructure,
        in text: NSString,
        operation: ColumnOperation
    ) -> RenderedTable {
        let originalColumnCount = max(
            structure.columns.count,
            structure.rows.map { row in
                row.cells.map(\.columnIndex).max().map { $0 + 1 } ?? 0
            }.max() ?? 0
        )
        var alignments = (0..<originalColumnCount).map { column -> MarkdownTableAlignment in
            structure.columns.first { $0.index == column }?.alignment ?? .none
        }
        var rowContents = structure.rows.map { row -> RowContent in
            let cells = (0..<originalColumnCount).map { column -> String in
                guard let cell = row.cells.first(where: { $0.columnIndex == column }),
                      cell.contentRange.location >= 0,
                      NSMaxRange(cell.contentRange) <= text.length else {
                    return ""
                }
                return text.substring(with: cell.contentRange)
            }
            return RowContent(index: row.index, cells: cells)
        }

        switch operation {
        case .insertColumn(let column):
            let insertionIndex = max(0, min(column, alignments.count))
            alignments.insert(.none, at: insertionIndex)
            rowContents = rowContents.map { row in
                var row = row
                row.cells.insert("", at: min(insertionIndex, row.cells.count))
                return row
            }
        case .deleteColumn(let column):
            let deletionIndex = max(0, min(column, max(0, alignments.count - 1)))
            if !alignments.isEmpty {
                alignments.remove(at: deletionIndex)
            }
            rowContents = rowContents.map { row in
                var row = row
                if deletionIndex < row.cells.count {
                    row.cells.remove(at: deletionIndex)
                }
                return row
            }
        case .setAlignment(let column, let alignment):
            let alignmentIndex = max(0, min(column, max(0, alignments.count - 1)))
            if !alignments.isEmpty {
                alignments[alignmentIndex] = alignment
            }
        case .resize(let columnCount, let bodyRowCount):
            let columnCount = max(1, columnCount)
            let bodyRowCount = max(1, bodyRowCount)
            if alignments.count < columnCount {
                alignments.append(contentsOf: Array(repeating: .none, count: columnCount - alignments.count))
            } else if alignments.count > columnCount {
                alignments = Array(alignments.prefix(columnCount))
            }
            rowContents = rowContents.map { row in
                var row = row
                row.cells = resizedCells(row.cells, count: columnCount)
                return row
            }
            let header = rowContents.first ?? RowContent(index: 0, cells: Array(repeating: "", count: columnCount))
            var bodyRows = rowContents.dropFirst().map { $0 }
            if bodyRows.count < bodyRowCount {
                let nextStart = (rowContents.map(\.index).max() ?? 0) + 1
                for offset in 0..<(bodyRowCount - bodyRows.count) {
                    bodyRows.append(RowContent(
                        index: nextStart + offset,
                        cells: Array(repeating: "", count: columnCount)
                    ))
                }
            } else if bodyRows.count > bodyRowCount {
                bodyRows = Array(bodyRows.prefix(bodyRowCount))
            }
            rowContents = [header] + bodyRows
        case .moveRow(let source, let target):
            guard source > 0,
                  source < rowContents.count,
                  target > 0,
                  target < rowContents.count else {
                break
            }
            let moved = rowContents.remove(at: source)
            rowContents.insert(moved, at: target)
        case .moveColumn(let source, let target):
            guard source >= 0,
                  source < alignments.count,
                  target >= 0,
                  target < alignments.count else {
                break
            }
            let movedAlignment = alignments.remove(at: source)
            alignments.insert(movedAlignment, at: target)
            rowContents = rowContents.map { row in
                var row = row
                guard source < row.cells.count,
                      target <= row.cells.count else {
                    return row
                }
                let movedCell = row.cells.remove(at: source)
                row.cells.insert(movedCell, at: min(target, row.cells.count))
                return row
            }
        }

        var rendered = ""
        var ranges: [CellKey: NSRange] = [:]
        for (offset, row) in rowContents.enumerated() {
            if offset > 0 {
                rendered.append("\n")
            }
            appendTableRow(row.cells, rowIndex: row.index, to: &rendered, ranges: &ranges)
            if offset == 0 {
                rendered.append("\n")
                rendered.append(delimiterRow(for: alignments))
            }
        }

        return RenderedTable(text: rendered, columnCount: alignments.count, contentRanges: ranges)
    }

    private static func appendTableRow(
        _ cells: [String],
        rowIndex: Int,
        to rendered: inout String,
        ranges: inout [CellKey: NSRange]
    ) {
        rendered.append("| ")
        for (column, content) in cells.enumerated() {
            let start = (rendered as NSString).length
            rendered.append(content)
            let contentLocation = content.isEmpty ? start + 1 : start
            ranges[CellKey(row: rowIndex, column: column)] = NSRange(
                location: contentLocation,
                length: (content as NSString).length
            )
            rendered.append(column == cells.count - 1 ? " |" : " | ")
        }
    }

    private static func delimiterRow(for alignments: [MarkdownTableAlignment]) -> String {
        "| \(alignments.map(delimiterCell(for:)).joined(separator: " | ")) |"
    }

    private static func delimiterCell(for alignment: MarkdownTableAlignment) -> String {
        switch alignment {
        case .none:
            return "---"
        case .left:
            return ":---"
        case .center:
            return ":---:"
        case .right:
            return "---:"
        }
    }

    private static func appendRowEdit(
        after structure: MarkdownTableStructure,
        at insertionLocation: Int?,
        selectedColumn: Int
    ) -> MarkdownTextEdit? {
        let columnCount = max(structure.columns.count, structure.rows.first?.cells.count ?? 0)
        guard columnCount > 0 else { return nil }

        let insertionLocation = insertionLocation
            ?? structure.rows.last.map { NSMaxRange($0.range) }
            ?? NSMaxRange(structure.delimiterRange)
        let row = emptyBodyRow(columnCount: columnCount)
        let replacement = "\n\(row)"
        let selectedColumn = max(0, min(selectedColumn, columnCount - 1))

        return MarkdownTextEdit(
            range: NSRange(location: insertionLocation, length: 0),
            replacement: replacement,
            selectedRange: NSRange(
                location: insertionLocation + emptyBodyCellContentOffset(column: selectedColumn),
                length: 0
            )
        )
    }

    private static func prependRowEdit(
        before row: MarkdownTableRow,
        in structure: MarkdownTableStructure,
        selectedColumn: Int
    ) -> MarkdownTextEdit? {
        let columnCount = max(structure.columns.count, structure.rows.first?.cells.count ?? 0)
        guard columnCount > 0 else { return nil }

        let replacement = "\(emptyBodyRow(columnCount: columnCount))\n"
        let selectedColumn = max(0, min(selectedColumn, columnCount - 1))

        return MarkdownTextEdit(
            range: NSRange(location: row.range.location, length: 0),
            replacement: replacement,
            selectedRange: NSRange(
                location: row.range.location + emptyBodyCellContentOffsetWithoutLeadingNewline(column: selectedColumn),
                length: 0
            )
        )
    }

    private static func emptyBodyRow(columnCount: Int) -> String {
        "| \(Array(repeating: "", count: columnCount).joined(separator: " | ")) |"
    }

    private static func resizedCells(_ cells: [String], count: Int) -> [String] {
        if cells.count < count {
            return cells + Array(repeating: "", count: count - cells.count)
        }
        return Array(cells.prefix(count))
    }

    private static func emptyBodyCellContentOffset(column: Int) -> Int {
        ("\n" as NSString).length + ((column + 1) * 3)
    }

    private static func emptyBodyCellContentOffsetWithoutLeadingNewline(column: Int) -> Int {
        (column + 1) * 3
    }

    private static func rowDeletionRange(for row: MarkdownTableRow, in text: NSString) -> NSRange {
        if row.range.location > 0,
           text.substring(with: NSRange(location: row.range.location - 1, length: 1)) == "\n" {
            return NSRange(location: row.range.location - 1, length: row.range.length + 1)
        }

        let rowEnd = NSMaxRange(row.range)
        if rowEnd < text.length,
           text.substring(with: NSRange(location: rowEnd, length: 1)) == "\n" {
            return NSRange(location: row.range.location, length: row.range.length + 1)
        }

        return row.range
    }

    private static func selectedCellAfterDeleting(
        row: MarkdownTableRow,
        column: Int,
        structure: MarkdownTableStructure,
        deletionRange: NSRange
    ) -> NSRange {
        let candidate = structure.rows.first { $0.index > row.index }
            ?? structure.rows.last { $0.index < row.index }

        guard let candidate,
              !candidate.cells.isEmpty else {
            return NSRange(location: deletionRange.location, length: 0)
        }

        let selectedColumn = max(0, min(column, candidate.cells.count - 1))
        return adjustedRange(candidate.cells[selectedColumn].contentRange, afterDeleting: deletionRange)
    }

    private static func adjustedRange(_ range: NSRange, afterDeleting deletionRange: NSRange) -> NSRange {
        guard range.location >= NSMaxRange(deletionRange) else { return range }
        return NSRange(location: range.location - deletionRange.length, length: range.length)
    }

    private static func selection(_ selection: NSRange, isInside cell: MarkdownTableCell) -> Bool {
        if selection.length == 0 {
            return contains(selection.location, inInclusiveRange: cell.contentRange)
                || contains(selection.location, inInclusiveRange: cell.range)
        }

        return NSIntersectionRange(selection, cell.contentRange).length > 0
            || NSIntersectionRange(selection, cell.range).length > 0
    }

    private static func selection(_ selection: NSRange, intersects range: NSRange) -> Bool {
        if selection.length == 0 {
            return contains(selection.location, inInclusiveRange: range)
        }
        return NSIntersectionRange(selection, range).length > 0
    }

    private static func nearestCellIndex(to selection: NSRange, in cells: [MarkdownTableCell]) -> Int? {
        guard !cells.isEmpty else { return nil }
        let location = selection.location
        return cells.indices.min { lhs, rhs in
            distance(from: location, to: cells[lhs].range) < distance(from: location, to: cells[rhs].range)
        }
    }

    private static func distance(from location: Int, to range: NSRange) -> Int {
        if contains(location, inInclusiveRange: range) {
            return 0
        }
        if location < range.location {
            return range.location - location
        }
        return location - NSMaxRange(range)
    }

    private static func contains(_ location: Int, inInclusiveRange range: NSRange) -> Bool {
        location >= range.location && location <= NSMaxRange(range)
    }

    private static func needsLeadingBlockSeparator(in text: NSString, at location: Int) -> Bool {
        guard location > 0, location <= text.length else { return false }
        return !isLineEnding(text.character(at: location - 1))
    }

    private static func needsTrailingBlockSeparator(in text: NSString, after location: Int) -> Bool {
        guard location >= 0, location < text.length else { return false }
        return !isLineEnding(text.character(at: location))
    }

    private static func isLineEnding(_ character: unichar) -> Bool {
        character == 10 || character == 13
    }
}
