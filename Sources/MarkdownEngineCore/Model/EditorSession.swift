//
//  EditorSession.swift
//  MarkdownEngineCore
//
//  Platform-neutral editor state, transactions, render invalidation, and
//  selection/composition models. Native adapters own input mechanics; this
//  session owns the model-first editing loop.
//

import Foundation

public enum EditorCommandSource: String, Sendable, Equatable {
    case typing
    case paste
    case delete
    case formatting
    case bus
    case programmatic
    case selection
    case composition
}

public struct EditorSelection: Sendable, Equatable {
    public var storageRange: NSRange
    public var displayRange: NSRange

    public init(storageRange: NSRange, displayRange: NSRange) {
        self.storageRange = storageRange
        self.displayRange = displayRange
    }

    public static func storage(_ range: NSRange, displayState: MarkdownDisplayState) -> EditorSelection {
        let safeStorage = clamped(range, inLength: (displayState.storage as NSString).length)
        return EditorSelection(
            storageRange: safeStorage,
            displayRange: displayState.displayRange(forStorageRange: safeStorage)
        )
    }

    public static func display(_ range: NSRange, displayState: MarkdownDisplayState) -> EditorSelection {
        let safeDisplay = clamped(range, inLength: (displayState.display as NSString).length)
        return EditorSelection(
            storageRange: displayState.storageRange(forDisplayRange: safeDisplay),
            displayRange: safeDisplay
        )
    }

    public var isCollapsed: Bool {
        storageRange.length == 0 && displayRange.length == 0
    }
}

public struct EditorCompositionState: Sendable, Equatable {
    public var markedText: String
    public var replacementSelection: EditorSelection
    public var markedSelection: NSRange
    public var isCommitting: Bool

    public init(
        markedText: String,
        replacementSelection: EditorSelection,
        markedSelection: NSRange,
        isCommitting: Bool = false
    ) {
        self.markedText = markedText
        self.replacementSelection = replacementSelection
        self.markedSelection = markedSelection
        self.isCommitting = isCommitting
    }

    public var isActive: Bool {
        !markedText.isEmpty || isCommitting
    }
}

public enum EditorOperationKind: String, Sendable, Equatable {
    case insert
    case delete
    case replace
}

public struct EditorOperation: Sendable, Equatable {
    public var range: NSRange
    public var replacement: String
    public var selectedRange: NSRange
    public var kind: EditorOperationKind

    public init(
        range: NSRange,
        replacement: String,
        selectedRange: NSRange,
        kind: EditorOperationKind? = nil
    ) {
        self.range = range
        self.replacement = replacement
        self.selectedRange = selectedRange
        if let kind {
            self.kind = kind
        } else if range.length == 0, !replacement.isEmpty {
            self.kind = .insert
        } else if range.length > 0, replacement.isEmpty {
            self.kind = .delete
        } else {
            self.kind = .replace
        }
    }

    public init(_ edit: MarkdownTextEdit, kind: EditorOperationKind? = nil) {
        self.init(
            range: edit.range,
            replacement: edit.replacement,
            selectedRange: edit.selectedRange,
            kind: kind
        )
    }

    public func applied(to source: String) -> String? {
        let nsSource = source as NSString
        guard range.location >= 0,
              range.length >= 0,
              NSMaxRange(range) <= nsSource.length else {
            return nil
        }
        return nsSource.replacingCharacters(in: range, with: replacement)
    }

    public func inverse(in source: String, previousSelection: NSRange) -> EditorOperation? {
        let nsSource = source as NSString
        guard range.location >= 0,
              range.length >= 0,
              NSMaxRange(range) <= nsSource.length else {
            return nil
        }
        let removed = nsSource.substring(with: range)
        let replacementLength = (replacement as NSString).length
        return EditorOperation(
            range: NSRange(location: range.location, length: replacementLength),
            replacement: removed,
            selectedRange: previousSelection
        )
    }
}

public enum EditorRenderInvalidation: Sendable, Equatable {
    case none
    case full
    case storageRanges([NSRange])
    case displayRanges([NSRange])
}

public struct EditorRenderPatch: Sendable, Equatable {
    public var oldSourceText: String
    public var newSourceText: String
    public var oldDisplayText: String
    public var newDisplayText: String
    public var invalidation: EditorRenderInvalidation
    public var selection: EditorSelection

    public init(
        oldSourceText: String,
        newSourceText: String,
        oldDisplayText: String,
        newDisplayText: String,
        invalidation: EditorRenderInvalidation,
        selection: EditorSelection
    ) {
        self.oldSourceText = oldSourceText
        self.newSourceText = newSourceText
        self.oldDisplayText = oldDisplayText
        self.newDisplayText = newDisplayText
        self.invalidation = invalidation
        self.selection = selection
    }

    public var requiresTextReplacement: Bool {
        oldDisplayText != newDisplayText
    }
}

public struct EditorState: Sendable, Equatable {
    public var documentId: String
    public var sourceText: String
    public var parsedDocument: MarkdownParsedDocument
    public var displayState: MarkdownDisplayState
    public var selection: EditorSelection
    public var activeTokenIndices: Set<Int>
    public var composition: EditorCompositionState?
    public var revision: Int

    public init(
        documentId: String,
        sourceText: String,
        parsedDocument: MarkdownParsedDocument,
        displayState: MarkdownDisplayState,
        selection: EditorSelection,
        activeTokenIndices: Set<Int>,
        composition: EditorCompositionState? = nil,
        revision: Int = 0
    ) {
        self.documentId = documentId
        self.sourceText = sourceText
        self.parsedDocument = parsedDocument
        self.displayState = displayState
        self.selection = selection
        self.activeTokenIndices = activeTokenIndices
        self.composition = composition
        self.revision = revision
    }
}

public struct EditorSelectionContext: Sendable, Equatable {
    public var selection: EditorSelection
    public var bold: MarkdownBoldSelectionState
    public var italic: MarkdownItalicSelectionState
    public var inlineCode: MarkdownInlineCodeSelectionState
    public var codeBlock: MarkdownCodeBlockSelectionState
    public var link: MarkdownLinkSelectionState
    public var wikiLink: MarkdownWikiLinkSelectionState
    public var heading: MarkdownHeadingSelectionState
    public var list: MarkdownListSelectionState
    public var taskCheckbox: MarkdownTaskCheckboxAvailability
    public var tableEdit: MarkdownTableEditAvailability
    public var canUndo: Bool
    public var canRedo: Bool

    public init(
        selection: EditorSelection,
        bold: MarkdownBoldSelectionState,
        italic: MarkdownItalicSelectionState,
        inlineCode: MarkdownInlineCodeSelectionState,
        codeBlock: MarkdownCodeBlockSelectionState,
        link: MarkdownLinkSelectionState,
        wikiLink: MarkdownWikiLinkSelectionState,
        heading: MarkdownHeadingSelectionState,
        list: MarkdownListSelectionState,
        taskCheckbox: MarkdownTaskCheckboxAvailability,
        tableEdit: MarkdownTableEditAvailability,
        canUndo: Bool,
        canRedo: Bool
    ) {
        self.selection = selection
        self.bold = bold
        self.italic = italic
        self.inlineCode = inlineCode
        self.codeBlock = codeBlock
        self.link = link
        self.wikiLink = wikiLink
        self.heading = heading
        self.list = list
        self.taskCheckbox = taskCheckbox
        self.tableEdit = tableEdit
        self.canUndo = canUndo
        self.canRedo = canRedo
    }

    public static func make(
        selection: EditorSelection,
        parsedDocument: MarkdownParsedDocument,
        canUndo: Bool,
        canRedo: Bool
    ) -> EditorSelectionContext {
        let selectedRange = selection.storageRange
        return EditorSelectionContext(
            selection: selection,
            bold: MarkdownFormattingRules.boldSelectionState(
                document: parsedDocument,
                selectedRange: selectedRange
            ),
            italic: MarkdownFormattingRules.italicSelectionState(
                document: parsedDocument,
                selectedRange: selectedRange
            ),
            inlineCode: MarkdownFormattingRules.inlineCodeSelectionState(
                document: parsedDocument,
                selectedRange: selectedRange
            ),
            codeBlock: MarkdownFormattingRules.codeBlockSelectionState(
                document: parsedDocument,
                selectedRange: selectedRange
            ),
            link: MarkdownFormattingRules.linkSelectionState(
                document: parsedDocument,
                selectedRange: selectedRange
            ),
            wikiLink: MarkdownFormattingRules.wikiLinkSelectionState(
                document: parsedDocument,
                selectedRange: selectedRange
            ),
            heading: MarkdownFormattingRules.headingSelectionState(
                document: parsedDocument,
                selectedRange: selectedRange
            ),
            list: MarkdownFormattingRules.listSelectionState(
                document: parsedDocument,
                selectedRange: selectedRange
            ),
            taskCheckbox: MarkdownTaskEditingRules.availability(
                in: parsedDocument,
                selectedRange: selectedRange
            ),
            tableEdit: MarkdownTableEditingRules.availability(
                in: parsedDocument,
                selectedRange: selectedRange
            ),
            canUndo: canUndo,
            canRedo: canRedo
        )
    }
}

public struct EditorViewSnapshot: Sendable, Equatable {
    public var documentId: String
    public var sourceText: String
    public var parsedDocument: MarkdownParsedDocument
    public var documentModel: MarkdownDocumentModel
    public var displayState: MarkdownDisplayState
    public var selection: EditorSelection
    public var selectionContext: EditorSelectionContext
    public var activeTokenIndices: Set<Int>
    public var composition: EditorCompositionState?
    public var revision: Int

    public var displayText: String {
        displayState.display
    }

    public var wikiLinkMetadata: [WikiLinkService.RangeKey: WikiLinkService.LinkMetadata] {
        displayState.wikiLinkMetadata
    }
}

public enum EditorCommand: Sendable, Equatable {
    case applyTextEdit(MarkdownTextEdit, source: EditorCommandSource)
    case applyOperation(EditorOperation, source: EditorCommandSource)
    case applyOperations([EditorOperation], source: EditorCommandSource)
    case insertText(String, replacing: NSRange?, source: EditorCommandSource)
    case deleteBackward(source: EditorCommandSource)
    case replaceSelection(String, source: EditorCommandSource)
    case pasteText(String, source: EditorCommandSource)
    case toggleBold(source: EditorCommandSource)
    case toggleItalic(source: EditorCommandSource)
    case toggleInlineCode(source: EditorCommandSource)
    case toggleCodeBlock(MarkdownCodeBlockEditCommand, source: EditorCommandSource)
    case applyHeading(MarkdownHeadingEditCommand, source: EditorCommandSource)
    case applyList(MarkdownListEditCommand, source: EditorCommandSource)
    case applyLink(MarkdownLinkEditCommand, source: EditorCommandSource)
    case applyWikiLink(MarkdownWikiLinkEditCommand, source: EditorCommandSource)
    case toggleTaskCheckbox(source: EditorCommandSource)
    case replaceDocument(text: String, selectedRange: NSRange?, source: EditorCommandSource)
    case undo(source: EditorCommandSource)
    case redo(source: EditorCommandSource)
    case setSelection(EditorSelection, source: EditorCommandSource)
    case beginComposition(EditorCompositionState)
    case updateComposition(EditorCompositionState)
    case commitComposition(String, replacementSelection: EditorSelection?, source: EditorCommandSource)
    case cancelComposition
    case clearComposition
}

public struct EditorTransaction: Sendable, Equatable {
    public var id: UUID
    public var command: EditorCommand
    public var operations: [EditorOperation]
    public var inverseOperations: [EditorOperation]
    public var before: EditorState
    public var after: EditorState
    public var renderPatch: EditorRenderPatch

    public init(
        id: UUID = UUID(),
        command: EditorCommand,
        operations: [EditorOperation],
        inverseOperations: [EditorOperation],
        before: EditorState,
        after: EditorState,
        renderPatch: EditorRenderPatch
    ) {
        self.id = id
        self.command = command
        self.operations = operations
        self.inverseOperations = inverseOperations
        self.before = before
        self.after = after
        self.renderPatch = renderPatch
    }
}

public struct EditorTransactionResult: Sendable, Equatable {
    public var state: EditorState
    public var transaction: EditorTransaction?
    public var renderPatch: EditorRenderPatch
    public var didChangeDocument: Bool
    public var didChangeSelection: Bool
    public var didChangeComposition: Bool

    public init(
        state: EditorState,
        transaction: EditorTransaction?,
        renderPatch: EditorRenderPatch,
        didChangeDocument: Bool,
        didChangeSelection: Bool,
        didChangeComposition: Bool
    ) {
        self.state = state
        self.transaction = transaction
        self.renderPatch = renderPatch
        self.didChangeDocument = didChangeDocument
        self.didChangeSelection = didChangeSelection
        self.didChangeComposition = didChangeComposition
    }
}

public enum EditorCommandPlanner {
    public static func operations(
        for command: EditorCommand,
        state: EditorState,
        configuration: MarkdownCoreConfiguration = .default
    ) -> [EditorOperation]? {
        let source = state.sourceText
        let selection = state.selection.storageRange
        let edit: MarkdownTextEdit?

        switch command {
        case .insertText(let text, let replacementRange, _):
            let range = replacementRange ?? selection
            edit = MarkdownTypingRules.edit(
                for: source,
                affectedRange: range,
                replacement: text,
                configuration: configuration
            ) ?? MarkdownTextEdit(
                range: range,
                replacement: text,
                selectedRange: NSRange(location: range.location + (text as NSString).length, length: 0)
            )

        case .deleteBackward:
            let nsSource = source as NSString
            if selection.length > 0 {
                edit = MarkdownTextEdit(range: selection, replacement: "", selectedRange: NSRange(location: selection.location, length: 0))
            } else if selection.location > 0, selection.location <= nsSource.length {
                let range = NSRange(location: selection.location - 1, length: 1)
                edit = MarkdownTypingRules.edit(
                    for: source,
                    affectedRange: range,
                    replacement: "",
                    configuration: configuration
                ) ?? MarkdownTextEdit(range: range, replacement: "", selectedRange: NSRange(location: range.location, length: 0))
            } else {
                edit = nil
            }

        case .replaceSelection(let text, _):
            edit = MarkdownTextEdit(
                range: selection,
                replacement: text,
                selectedRange: NSRange(location: selection.location + (text as NSString).length, length: 0)
            )

        case .pasteText(let text, _):
            let replacement = MarkdownPasteRules.sanitizedText(text)
            edit = MarkdownTextEdit(
                range: selection,
                replacement: replacement,
                selectedRange: NSRange(location: selection.location + (replacement as NSString).length, length: 0)
            )

        case .toggleBold:
            edit = MarkdownFormattingRules.toggleBold(text: source, selectedRange: selection)
        case .toggleItalic:
            edit = MarkdownFormattingRules.toggleItalic(text: source, selectedRange: selection)
        case .toggleInlineCode:
            edit = MarkdownFormattingRules.toggleInlineCode(text: source, selectedRange: selection)
        case .toggleCodeBlock(let editCommand, _):
            edit = MarkdownFormattingRules.toggleCodeBlock(command: editCommand, text: source, selectedRange: selection)
        case .applyHeading(let editCommand, _):
            edit = MarkdownFormattingRules.applyHeading(command: editCommand, text: source, selectedRange: selection)
        case .applyList(let editCommand, _):
            edit = MarkdownFormattingRules.applyList(command: editCommand, text: source, selectedRange: selection)
        case .applyLink(let editCommand, _):
            edit = MarkdownFormattingRules.applyLink(command: editCommand, text: source, selectedRange: selection)
        case .applyWikiLink(let editCommand, _):
            edit = MarkdownFormattingRules.applyWikiLink(command: editCommand, text: source, selectedRange: selection)
        case .toggleTaskCheckbox:
            edit = MarkdownTaskEditingRules.toggleCheckboxEdit(
                in: state.parsedDocument,
                selectedRange: selection
            )

        case .commitComposition(let text, let replacementSelection, _):
            let range = replacementSelection?.storageRange
                ?? state.composition?.replacementSelection.storageRange
                ?? selection
            edit = MarkdownTextEdit(
                range: range,
                replacement: text,
                selectedRange: NSRange(location: range.location + (text as NSString).length, length: 0)
            )

        case .applyTextEdit(let textEdit, _):
            edit = textEdit
        case .applyOperation(let operation, _):
            return [operation]
        case .applyOperations(let operations, _):
            return operations
        case .replaceDocument, .undo, .redo, .setSelection, .beginComposition,
             .updateComposition, .cancelComposition, .clearComposition:
            return nil
        }

        guard let edit else { return nil }
        return EditorSession.operations(for: edit, in: source)
    }
}

public struct EditorSession: Sendable {
    public static let defaultHistoryLimit = 100

    public private(set) var state: EditorState
    public private(set) var history: [EditorTransaction]
    public private(set) var redoHistory: [EditorTransaction]
    public var configuration: MarkdownCoreConfiguration
    public let historyLimit: Int
    private var parsedDocumentMemo: ParsedDocumentMemo?

    private struct ParsedDocumentMemo: Sendable, Equatable {
        var text: String
        var syntaxExtensions: MarkdownSyntaxExtensionOptions
        var document: MarkdownParsedDocument
    }

    public var canUndo: Bool { !history.isEmpty }
    public var canRedo: Bool { !redoHistory.isEmpty }
    public var viewSnapshot: EditorViewSnapshot {
        EditorViewSnapshot(
            documentId: state.documentId,
            sourceText: state.sourceText,
            parsedDocument: state.parsedDocument,
            documentModel: state.displayState.documentModel,
            displayState: state.displayState,
            selection: state.selection,
            selectionContext: selectionContext,
            activeTokenIndices: state.activeTokenIndices,
            composition: state.composition,
            revision: state.revision
        )
    }

    private mutating func appendUndoTransaction(_ transaction: EditorTransaction) {
        let limit = historyLimit
        guard limit > 0 else { return }
        history.append(transaction)
        Self.trimHistory(&history, limit: limit)
    }

    private mutating func appendRedoTransaction(_ transaction: EditorTransaction) {
        let limit = historyLimit
        guard limit > 0 else { return }
        redoHistory.append(transaction)
        Self.trimHistory(&redoHistory, limit: limit)
    }

    private static func trimHistory(_ transactions: inout [EditorTransaction], limit: Int) {
        let overflow = transactions.count - limit
        if overflow > 0 {
            transactions.removeFirst(overflow)
        }
    }

    public var selectionContext: EditorSelectionContext {
        EditorSelectionContext.make(
            selection: state.selection,
            parsedDocument: state.parsedDocument,
            canUndo: canUndo,
            canRedo: canRedo
        )
    }

    public init(
        documentId: String = "default",
        text: String,
        configuration: MarkdownCoreConfiguration = .default,
        selectedRange: NSRange = NSRange(location: 0, length: 0),
        historyLimit: Int = Self.defaultHistoryLimit
    ) {
        self.configuration = configuration
        self.historyLimit = max(0, historyLimit)
        self.history = []
        self.redoHistory = []
        self.state = Self.makeState(
            documentId: documentId,
            sourceText: text,
            configuration: configuration,
            selectedStorageRange: selectedRange,
            composition: nil,
            revision: 0
        )
        self.parsedDocumentMemo = ParsedDocumentMemo(
            text: state.sourceText,
            syntaxExtensions: configuration.syntaxExtensions,
            document: state.parsedDocument
        )
    }

    public mutating func parsedDocument(
        for sourceText: String,
        document precomputedDocument: MarkdownParsedDocument? = nil
    ) -> MarkdownParsedDocument {
        if let precomputedDocument,
           precomputedDocument.matches(text: sourceText, syntaxExtensions: configuration.syntaxExtensions) {
            parsedDocumentMemo = ParsedDocumentMemo(
                text: sourceText,
                syntaxExtensions: configuration.syntaxExtensions,
                document: precomputedDocument
            )
            return precomputedDocument
        }

        if state.sourceText == sourceText {
            parsedDocumentMemo = ParsedDocumentMemo(
                text: sourceText,
                syntaxExtensions: configuration.syntaxExtensions,
                document: state.parsedDocument
            )
            return state.parsedDocument
        }

        if let parsedDocumentMemo,
           parsedDocumentMemo.text == sourceText,
           parsedDocumentMemo.syntaxExtensions == configuration.syntaxExtensions {
            return parsedDocumentMemo.document
        }

        let document = MarkdownParsedDocument.parse(sourceText, configuration: configuration)
        parsedDocumentMemo = ParsedDocumentMemo(
            text: sourceText,
            syntaxExtensions: configuration.syntaxExtensions,
            document: document
        )
        return document
    }

    // Inverse operations contain UTF-16 offsets into one specific document version.
    private mutating func invalidateHistoryForReplacement(documentId: String, text: String) {
        guard state.documentId != documentId || state.sourceText != text else { return }
        history.removeAll()
        redoHistory.removeAll()
        state.revision += 1
        state.composition = nil
    }

    @discardableResult
    public mutating func replaceExternalState(
        documentId: String? = nil,
        text: String,
        configuration: MarkdownCoreConfiguration? = nil,
        selectedStorageRange: NSRange? = nil,
        composition: EditorCompositionState? = nil
    ) -> EditorState {
        if let configuration {
            self.configuration = configuration
        }
        let nextDocumentId = documentId ?? state.documentId
        let selection = selectedStorageRange ?? (nextDocumentId == state.documentId
            ? state.selection.storageRange : NSRange(location: 0, length: 0))
        invalidateHistoryForReplacement(documentId: nextDocumentId, text: text)
        state = Self.makeState(
            documentId: nextDocumentId,
            sourceText: text,
            configuration: self.configuration,
            selectedStorageRange: selection,
            composition: composition,
            revision: state.revision
        )
        parsedDocumentMemo = ParsedDocumentMemo(
            text: state.sourceText,
            syntaxExtensions: self.configuration.syntaxExtensions,
            document: state.parsedDocument
        )
        return state
    }

    @discardableResult
    public mutating func replacePrecomputedExternalState(
        documentId: String? = nil,
        text: String,
        parsedDocument: MarkdownParsedDocument,
        displayState: MarkdownDisplayState,
        selectedStorageRange: NSRange? = nil,
        activeTokenIndices: Set<Int>? = nil,
        composition: EditorCompositionState? = nil
    ) -> EditorState {
        let nextDocumentId = documentId ?? state.documentId
        guard parsedDocument.matches(text: text, syntaxExtensions: configuration.syntaxExtensions),
              displayState.storage == text else {
            return replaceExternalState(
                documentId: nextDocumentId,
                text: text,
                selectedStorageRange: selectedStorageRange,
                composition: composition
            )
        }
        let selectionRange = selectedStorageRange ?? (nextDocumentId == state.documentId
            ? state.selection.storageRange : NSRange(location: 0, length: 0))
        invalidateHistoryForReplacement(documentId: nextDocumentId, text: text)
        let safeSelection = clamped(selectionRange, inLength: (text as NSString).length)
        let selection = EditorSelection.storage(safeSelection, displayState: displayState)
        state = EditorState(
            documentId: nextDocumentId,
            sourceText: text,
            parsedDocument: parsedDocument,
            displayState: displayState,
            selection: selection,
            activeTokenIndices: activeTokenIndices ?? displayState.activeTokenIndices,
            composition: composition,
            revision: state.revision
        )
        parsedDocumentMemo = ParsedDocumentMemo(
            text: state.sourceText,
            syntaxExtensions: configuration.syntaxExtensions,
            document: state.parsedDocument
        )
        return state
    }

    @discardableResult
    public mutating func replacePresentationState(
        displayState nextDisplayState: MarkdownDisplayState? = nil,
        activeTokenIndices nextActiveTokenIndices: Set<Int>? = nil,
        selectedStorageRange: NSRange? = nil
    ) -> EditorState {
        if let nextDisplayState {
            if state.sourceText != nextDisplayState.storage {
                invalidateHistoryForReplacement(documentId: state.documentId, text: nextDisplayState.storage)
                state.parsedDocument = MarkdownParsedDocument.parse(
                    nextDisplayState.storage,
                    configuration: configuration
                )
                parsedDocumentMemo = ParsedDocumentMemo(
                    text: nextDisplayState.storage,
                    syntaxExtensions: configuration.syntaxExtensions,
                    document: state.parsedDocument
                )
            }
            state.sourceText = nextDisplayState.storage
            state.displayState = nextDisplayState
            state.activeTokenIndices = nextActiveTokenIndices ?? nextDisplayState.activeTokenIndices
        } else if let nextActiveTokenIndices {
            state.activeTokenIndices = nextActiveTokenIndices
        }

        if selectedStorageRange != nil || nextDisplayState != nil {
            state.selection = .storage(selectedStorageRange ?? state.selection.storageRange, displayState: state.displayState)
        }
        return state
    }

    @discardableResult
    public mutating func dispatch(_ command: EditorCommand) -> EditorTransactionResult {
        switch command {
        case .applyTextEdit(let edit, let source):
            return apply(Self.operations(for: edit, in: state.sourceText), command: command, source: source)

        case .applyOperation(let operation, let source):
            return apply([operation], command: command, source: source)

        case .applyOperations(let operations, let source):
            return apply(operations, command: command, source: source)

        case .insertText(_, _, let source),
             .deleteBackward(let source),
             .replaceSelection(_, let source),
             .pasteText(_, let source),
             .toggleBold(let source),
             .toggleItalic(let source),
             .toggleInlineCode(let source),
             .toggleCodeBlock(_, let source),
             .applyHeading(_, let source),
             .applyList(_, let source),
             .applyLink(_, let source),
             .applyWikiLink(_, let source),
             .toggleTaskCheckbox(let source),
             .commitComposition(_, _, let source):
            return apply(
                EditorCommandPlanner.operations(
                    for: command,
                    state: state,
                    configuration: configuration
                ) ?? [],
                command: command,
                source: source
            )

        case .replaceDocument(let text, let selectedRange, let source):
            let before = state
            let selection = selectedRange ?? NSRange(location: 0, length: 0)
            state = Self.makeState(
                documentId: before.documentId,
                sourceText: text,
                configuration: configuration,
                selectedStorageRange: selection,
                composition: nil,
                revision: before.revision + 1
            )
            parsedDocumentMemo = ParsedDocumentMemo(
                text: state.sourceText,
                syntaxExtensions: configuration.syntaxExtensions,
                document: state.parsedDocument
            )
            let operation = EditorOperation(
                range: NSRange(location: 0, length: (before.sourceText as NSString).length),
                replacement: text,
                selectedRange: selection,
                kind: .replace
            )
            let inverse = operation.inverse(
                in: before.sourceText,
                previousSelection: before.selection.storageRange
            ).map { [$0] } ?? []
            let patch = Self.renderPatch(before: before, after: state, operations: [operation])
            let transaction = EditorTransaction(
                command: command,
                operations: [operation],
                inverseOperations: inverse,
                before: before,
                after: state,
                renderPatch: patch
            )
            if source != .composition {
                appendUndoTransaction(transaction)
                redoHistory.removeAll()
            }
            return EditorTransactionResult(
                state: state,
                transaction: transaction,
                renderPatch: patch,
                didChangeDocument: true,
                didChangeSelection: before.selection != state.selection,
                didChangeComposition: before.composition != state.composition
            )

        case .undo:
            return undoLast(command: command)

        case .redo:
            return redoLast(command: command)

        case .setSelection(let selection, _):
            let before = state
            state = Self.makeSelectionState(
                from: before,
                configuration: configuration,
                selectedStorageRange: selection.storageRange
            )
            let patch = Self.renderPatch(before: before, after: state, operations: [])
            return EditorTransactionResult(
                state: state,
                transaction: nil,
                renderPatch: patch,
                didChangeDocument: false,
                didChangeSelection: before.selection != state.selection,
                didChangeComposition: false
            )

        case .beginComposition(let composition):
            let before = state
            state.composition = composition
            let patch = Self.renderPatch(before: before, after: state, operations: [])
            return EditorTransactionResult(
                state: state,
                transaction: nil,
                renderPatch: patch,
                didChangeDocument: false,
                didChangeSelection: false,
                didChangeComposition: before.composition != state.composition
            )

        case .updateComposition(let composition):
            let before = state
            state.composition = composition
            let patch = Self.renderPatch(before: before, after: state, operations: [])
            return EditorTransactionResult(
                state: state,
                transaction: nil,
                renderPatch: patch,
                didChangeDocument: false,
                didChangeSelection: false,
                didChangeComposition: before.composition != state.composition
            )

        case .cancelComposition:
            let before = state
            state.composition = nil
            let patch = Self.renderPatch(before: before, after: state, operations: [])
            return EditorTransactionResult(
                state: state,
                transaction: nil,
                renderPatch: patch,
                didChangeDocument: false,
                didChangeSelection: false,
                didChangeComposition: before.composition != nil
            )

        case .clearComposition:
            let before = state
            state.composition = nil
            let patch = Self.renderPatch(before: before, after: state, operations: [])
            return EditorTransactionResult(
                state: state,
                transaction: nil,
                renderPatch: patch,
                didChangeDocument: false,
                didChangeSelection: false,
                didChangeComposition: before.composition != nil
            )
        }
    }

    @discardableResult
    public mutating func undo(source: EditorCommandSource = .programmatic) -> EditorTransactionResult {
        dispatch(.undo(source: source))
    }

    @discardableResult
    public mutating func redo(source: EditorCommandSource = .programmatic) -> EditorTransactionResult {
        dispatch(.redo(source: source))
    }

    @discardableResult
    public mutating func applySourceFastPathTextEdit(
        _ edit: MarkdownTextEdit,
        source: EditorCommandSource = .paste
    ) -> EditorTransactionResult {
        applyFastPath(
            Self.operations(for: edit, in: state.sourceText),
            command: .applyTextEdit(edit, source: source),
            source: source
        )
    }

    @discardableResult
    public mutating func applyPrecomputedTextEdit(
        _ edit: MarkdownTextEdit,
        parsedDocument: MarkdownParsedDocument,
        displayState: MarkdownDisplayState,
        activeTokenIndices: Set<Int>,
        source: EditorCommandSource
    ) -> EditorTransactionResult {
        let command = EditorCommand.applyTextEdit(edit, source: source)
        let operations = Self.operations(for: edit, in: state.sourceText)
        let before = state
        guard !operations.isEmpty else {
            let patch = Self.renderPatch(before: before, after: before, operations: [])
            return EditorTransactionResult(
                state: before,
                transaction: nil,
                renderPatch: patch,
                didChangeDocument: false,
                didChangeSelection: false,
                didChangeComposition: false
            )
        }

        var nextSource = before.sourceText
        var inverseOperationsInApplicationOrder: [EditorOperation] = []
        var previousSelection = before.selection.storageRange
        for operation in operations {
            guard let inverse = operation.inverse(
                in: nextSource,
                previousSelection: previousSelection
            ),
                  let operationResult = operation.applied(to: nextSource) else {
                let patch = Self.renderPatch(before: before, after: before, operations: [])
                return EditorTransactionResult(
                    state: before,
                    transaction: nil,
                    renderPatch: patch,
                    didChangeDocument: false,
                    didChangeSelection: false,
                    didChangeComposition: false
                )
            }
            inverseOperationsInApplicationOrder.append(inverse)
            nextSource = operationResult
            previousSelection = operation.selectedRange
        }

        guard parsedDocument.matches(text: nextSource, syntaxExtensions: configuration.syntaxExtensions),
              displayState.storage == nextSource else {
            return apply(operations, command: command, source: source)
        }

        let selectedRange = operations.last?.selectedRange ?? before.selection.storageRange
        let safeSelection = clamped(selectedRange, inLength: (nextSource as NSString).length)
        state = EditorState(
            documentId: before.documentId,
            sourceText: nextSource,
            parsedDocument: parsedDocument,
            displayState: displayState,
            selection: .storage(safeSelection, displayState: displayState),
            activeTokenIndices: activeTokenIndices,
            composition: nil,
            revision: before.revision + 1
        )
        parsedDocumentMemo = ParsedDocumentMemo(
            text: state.sourceText,
            syntaxExtensions: configuration.syntaxExtensions,
            document: state.parsedDocument
        )
        let patch = Self.renderPatch(before: before, after: state, operations: operations)
        let inverseOperations = Array(inverseOperationsInApplicationOrder.reversed())
        let transaction = EditorTransaction(
            command: command,
            operations: operations,
            inverseOperations: inverseOperations,
            before: before,
            after: state,
            renderPatch: patch
        )
        if source != .composition {
            appendUndoTransaction(transaction)
            redoHistory.removeAll()
        }
        return EditorTransactionResult(
            state: state,
            transaction: transaction,
            renderPatch: patch,
            didChangeDocument: before.sourceText != state.sourceText,
            didChangeSelection: before.selection != state.selection,
            didChangeComposition: before.composition != state.composition
        )
    }

    private mutating func apply(
        _ operations: [EditorOperation],
        command: EditorCommand,
        source: EditorCommandSource
    ) -> EditorTransactionResult {
        let before = state
        guard !operations.isEmpty else {
            let patch = Self.renderPatch(before: before, after: before, operations: [])
            return EditorTransactionResult(
                state: before,
                transaction: nil,
                renderPatch: patch,
                didChangeDocument: false,
                didChangeSelection: false,
                didChangeComposition: false
            )
        }

        var nextSource = before.sourceText
        var inverseOperationsInApplicationOrder: [EditorOperation] = []
        var previousSelection = before.selection.storageRange
        for operation in operations {
            guard let inverse = operation.inverse(
                in: nextSource,
                previousSelection: previousSelection
            ),
                  let operationResult = operation.applied(to: nextSource) else {
                let patch = Self.renderPatch(before: before, after: before, operations: [])
                return EditorTransactionResult(
                    state: before,
                    transaction: nil,
                    renderPatch: patch,
                    didChangeDocument: false,
                    didChangeSelection: false,
                    didChangeComposition: false
                )
            }
            inverseOperationsInApplicationOrder.append(inverse)
            nextSource = operationResult
            previousSelection = operation.selectedRange
        }

        state = Self.makeState(
            documentId: before.documentId,
            sourceText: nextSource,
            configuration: configuration,
            selectedStorageRange: operations.last?.selectedRange ?? before.selection.storageRange,
            composition: nil,
            revision: before.revision + 1
        )
        parsedDocumentMemo = ParsedDocumentMemo(
            text: state.sourceText,
            syntaxExtensions: configuration.syntaxExtensions,
            document: state.parsedDocument
        )
        let patch = Self.renderPatch(before: before, after: state, operations: operations)
        let inverseOperations = Array(inverseOperationsInApplicationOrder.reversed())
        let transaction = EditorTransaction(
            command: command,
            operations: operations,
            inverseOperations: inverseOperations,
            before: before,
            after: state,
            renderPatch: patch
        )
        if source != .composition {
            appendUndoTransaction(transaction)
            redoHistory.removeAll()
        }
        return EditorTransactionResult(
            state: state,
            transaction: transaction,
            renderPatch: patch,
            didChangeDocument: before.sourceText != state.sourceText,
            didChangeSelection: before.selection != state.selection,
            didChangeComposition: before.composition != state.composition
        )
    }

    private mutating func applyFastPath(
        _ operations: [EditorOperation],
        command: EditorCommand,
        source: EditorCommandSource
    ) -> EditorTransactionResult {
        let before = state
        guard !operations.isEmpty else {
            let patch = Self.renderPatch(before: before, after: before, operations: [])
            return EditorTransactionResult(
                state: before,
                transaction: nil,
                renderPatch: patch,
                didChangeDocument: false,
                didChangeSelection: false,
                didChangeComposition: false
            )
        }

        var nextSource = before.sourceText
        var inverseOperationsInApplicationOrder: [EditorOperation] = []
        var previousSelection = before.selection.storageRange
        for operation in operations {
            guard let inverse = operation.inverse(
                in: nextSource,
                previousSelection: previousSelection
            ),
                  let operationResult = operation.applied(to: nextSource) else {
                let patch = Self.renderPatch(before: before, after: before, operations: [])
                return EditorTransactionResult(
                    state: before,
                    transaction: nil,
                    renderPatch: patch,
                    didChangeDocument: false,
                    didChangeSelection: false,
                    didChangeComposition: false
                )
            }
            inverseOperationsInApplicationOrder.append(inverse)
            nextSource = operationResult
            previousSelection = operation.selectedRange
        }

        let displayState = MarkdownDisplayService.makeSourceIdentityState(from: nextSource)
        let parsedDocument = MarkdownParsedDocument.sourceIdentityPlaceholder(
            nextSource,
            syntaxExtensions: configuration.syntaxExtensions,
            model: displayState.documentModel
        )
        state = EditorState(
            documentId: before.documentId,
            sourceText: nextSource,
            parsedDocument: parsedDocument,
            displayState: displayState,
            selection: .storage(operations.last?.selectedRange ?? before.selection.storageRange, displayState: displayState),
            activeTokenIndices: [],
            composition: nil,
            revision: before.revision + 1
        )
        parsedDocumentMemo = ParsedDocumentMemo(
            text: state.sourceText,
            syntaxExtensions: configuration.syntaxExtensions,
            document: state.parsedDocument
        )
        let patch = Self.renderPatch(before: before, after: state, operations: operations)
        let inverseOperations = Array(inverseOperationsInApplicationOrder.reversed())
        let transaction = EditorTransaction(
            command: command,
            operations: operations,
            inverseOperations: inverseOperations,
            before: before,
            after: state,
            renderPatch: patch
        )
        if source != .composition {
            appendUndoTransaction(transaction)
            redoHistory.removeAll()
        }
        return EditorTransactionResult(
            state: state,
            transaction: transaction,
            renderPatch: patch,
            didChangeDocument: before.sourceText != state.sourceText,
            didChangeSelection: before.selection != state.selection,
            didChangeComposition: before.composition != state.composition
        )
    }

    public static func operations(for edit: MarkdownTextEdit, in source: String) -> [EditorOperation] {
        let nsSource = source as NSString
        guard edit.range.location >= 0,
              edit.range.length >= 0,
              NSMaxRange(edit.range) <= nsSource.length else {
            return [EditorOperation(edit)]
        }

        let original = nsSource.substring(with: edit.range)
        guard let insertions = insertionOnlyDiff(from: original, to: edit.replacement),
              !insertions.isEmpty else {
            return [EditorOperation(edit)]
        }

        var insertedLength = 0
        var operations: [EditorOperation] = []
        for insertion in insertions {
            let length = (insertion.text as NSString).length
            let location = edit.range.location + insertion.location + insertedLength
            insertedLength += length
            operations.append(EditorOperation(
                range: NSRange(location: location, length: 0),
                replacement: insertion.text,
                selectedRange: NSRange(location: location + length, length: 0),
                kind: .insert
            ))
        }

        operations[operations.count - 1].selectedRange = edit.selectedRange
        return operations
    }

    private static func insertionOnlyDiff(
        from original: String,
        to replacement: String
    ) -> [(location: Int, text: String)]? {
        let original = original as NSString
        let replacement = replacement as NSString
        var originalIndex = 0
        var replacementIndex = 0
        var insertions: [(location: Int, text: String)] = []

        while originalIndex < original.length || replacementIndex < replacement.length {
            if originalIndex < original.length,
               replacementIndex < replacement.length,
               original.character(at: originalIndex) == replacement.character(at: replacementIndex) {
                originalIndex += 1
                replacementIndex += 1
                continue
            }

            guard replacementIndex < replacement.length else {
                return nil
            }

            let insertionLocation = originalIndex
            let insertionStart = replacementIndex
            while replacementIndex < replacement.length {
                if originalIndex < original.length,
                   replacement.character(at: replacementIndex) == original.character(at: originalIndex) {
                    break
                }
                replacementIndex += 1
            }

            let insertionLength = replacementIndex - insertionStart
            guard insertionLength > 0 else {
                return nil
            }
            insertions.append((
                location: insertionLocation,
                text: replacement.substring(with: NSRange(location: insertionStart, length: insertionLength))
            ))
        }

        guard originalIndex == original.length,
              replacementIndex == replacement.length else {
            return nil
        }
        return insertions
    }

    private mutating func undoLast(command: EditorCommand) -> EditorTransactionResult {
        guard let original = history.popLast() else {
            return Self.noChangeResult(state: state)
        }
        let before = state
        guard let after = Self.makeState(
            byApplying: original.inverseOperations,
            to: before,
            configuration: configuration
        ) else {
            appendUndoTransaction(original)
            return Self.noChangeResult(state: before)
        }
        state = after
        parsedDocumentMemo = ParsedDocumentMemo(
            text: state.sourceText,
            syntaxExtensions: configuration.syntaxExtensions,
            document: state.parsedDocument
        )
        appendRedoTransaction(original)
        let patch = Self.renderPatch(before: before, after: after, operations: original.inverseOperations)
        let transaction = EditorTransaction(
            command: command,
            operations: original.inverseOperations,
            inverseOperations: original.operations,
            before: before,
            after: after,
            renderPatch: patch
        )
        return EditorTransactionResult(
            state: after,
            transaction: transaction,
            renderPatch: patch,
            didChangeDocument: before.sourceText != after.sourceText,
            didChangeSelection: before.selection != after.selection,
            didChangeComposition: before.composition != after.composition
        )
    }

    private mutating func redoLast(command: EditorCommand) -> EditorTransactionResult {
        guard let original = redoHistory.popLast() else {
            return Self.noChangeResult(state: state)
        }
        let before = state
        guard let after = Self.makeState(
            byApplying: original.operations,
            to: before,
            configuration: configuration
        ) else {
            appendRedoTransaction(original)
            return Self.noChangeResult(state: before)
        }
        state = after
        parsedDocumentMemo = ParsedDocumentMemo(
            text: state.sourceText,
            syntaxExtensions: configuration.syntaxExtensions,
            document: state.parsedDocument
        )
        appendUndoTransaction(original)
        let patch = Self.renderPatch(before: before, after: after, operations: original.operations)
        let transaction = EditorTransaction(
            command: command,
            operations: original.operations,
            inverseOperations: original.inverseOperations,
            before: before,
            after: after,
            renderPatch: patch
        )
        return EditorTransactionResult(
            state: after,
            transaction: transaction,
            renderPatch: patch,
            didChangeDocument: before.sourceText != after.sourceText,
            didChangeSelection: before.selection != after.selection,
            didChangeComposition: before.composition != after.composition
        )
    }

    private static func makeState(
        byApplying operations: [EditorOperation],
        to before: EditorState,
        configuration: MarkdownCoreConfiguration
    ) -> EditorState? {
        var sourceText = before.sourceText
        var selectedRange = before.selection.storageRange
        for operation in operations {
            guard let nextSource = operation.applied(to: sourceText) else {
                return nil
            }
            sourceText = nextSource
            selectedRange = operation.selectedRange
        }
        return makeState(
            documentId: before.documentId,
            sourceText: sourceText,
            configuration: configuration,
            selectedStorageRange: selectedRange,
            composition: nil,
            revision: before.revision + 1
        )
    }

    private static func noChangeResult(state: EditorState) -> EditorTransactionResult {
        let patch = renderPatch(before: state, after: state, operations: [])
        return EditorTransactionResult(
            state: state,
            transaction: nil,
            renderPatch: patch,
            didChangeDocument: false,
            didChangeSelection: false,
            didChangeComposition: false
        )
    }

    private static func makeState(
        documentId: String,
        sourceText: String,
        configuration: MarkdownCoreConfiguration,
        selectedStorageRange: NSRange,
        composition: EditorCompositionState?,
        revision: Int
    ) -> EditorState {
        let parsed = MarkdownParsedDocument.parse(sourceText, configuration: configuration)
        let safeStorageSelection = clamped(selectedStorageRange, inLength: (sourceText as NSString).length)
        let activeTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: safeStorageSelection,
            markup: parsed.markup,
            in: sourceText as NSString
        )
        let displayState = MarkdownDisplayService.makeDisplayState(
            from: sourceText,
            mode: configuration.editingMode,
            activeTokenIndices: activeTokens,
            configuration: configuration
        )
        return EditorState(
            documentId: documentId,
            sourceText: sourceText,
            parsedDocument: parsed,
            displayState: displayState,
            selection: .storage(safeStorageSelection, displayState: displayState),
            activeTokenIndices: activeTokens,
            composition: composition,
            revision: revision
        )
    }

    private static func makeSelectionState(
        from before: EditorState,
        configuration: MarkdownCoreConfiguration,
        selectedStorageRange: NSRange
    ) -> EditorState {
        let safeStorageSelection = clamped(
            selectedStorageRange,
            inLength: (before.sourceText as NSString).length
        )
        let activeTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: safeStorageSelection,
            markup: before.parsedDocument.markup,
            in: before.sourceText as NSString
        )
        let displayState: MarkdownDisplayState
        if activeTokens == before.activeTokenIndices {
            displayState = before.displayState
        } else {
            displayState = MarkdownDisplayService.makeDisplayState(
                from: before.sourceText,
                mode: configuration.editingMode,
                activeTokenIndices: activeTokens,
                configuration: configuration
            )
        }
        var next = before
        next.displayState = displayState
        next.selection = .storage(safeStorageSelection, displayState: displayState)
        next.activeTokenIndices = activeTokens
        return next
    }

    private static func renderPatch(
        before: EditorState,
        after: EditorState,
        operations: [EditorOperation]
    ) -> EditorRenderPatch {
        let invalidation: EditorRenderInvalidation
        if before.sourceText == after.sourceText,
           before.displayState.display == after.displayState.display {
            invalidation = before.selection == after.selection ? .none : .displayRanges([
                before.selection.displayRange,
                after.selection.displayRange
            ])
        } else if !operations.isEmpty {
            let affectedStorageRanges = operations.map { operation in
                let replacementLength = (operation.replacement as NSString).length
                return NSRange(
                    location: operation.range.location,
                    length: max(operation.range.length, replacementLength)
                )
            }
            invalidation = .storageRanges(normalized(affectedStorageRanges))
        } else {
            invalidation = .full
        }
        return EditorRenderPatch(
            oldSourceText: before.sourceText,
            newSourceText: after.sourceText,
            oldDisplayText: before.displayState.display,
            newDisplayText: after.displayState.display,
            invalidation: invalidation,
            selection: after.selection
        )
    }
}

private func normalized(_ ranges: [NSRange]) -> [NSRange] {
    let sorted = ranges
        .filter { $0.location != NSNotFound && $0.length > 0 }
        .sorted { lhs, rhs in
            lhs.location == rhs.location ? lhs.length < rhs.length : lhs.location < rhs.location
        }
    guard !sorted.isEmpty else { return [] }

    var result: [NSRange] = []
    for range in sorted {
        guard let last = result.last else {
            result.append(range)
            continue
        }
        if range.location <= NSMaxRange(last) {
            result[result.count - 1] = NSRange(
                location: last.location,
                length: max(NSMaxRange(last), NSMaxRange(range)) - last.location
            )
        } else {
            result.append(range)
        }
    }
    return result
}

private func clamped(_ range: NSRange, inLength length: Int) -> NSRange {
    guard range.location != NSNotFound else { return NSRange(location: 0, length: 0) }
    let location = min(max(0, range.location), length)
    let requestedEnd = range.length < 0 ? location : NSMaxRange(range)
    let end = min(max(location, requestedEnd), length)
    return NSRange(location: location, length: end - location)
}
