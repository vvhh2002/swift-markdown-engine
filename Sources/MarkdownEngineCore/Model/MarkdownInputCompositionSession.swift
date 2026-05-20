//
//  MarkdownInputCompositionSession.swift
//  MarkdownEngineCore
//
//  Shared range normalization for input-method marked text.
//

import Foundation

public struct MarkdownInputCompositionSession: Sendable, Equatable {
    public var displayLength: Int
    public var storageLength: Int
    public var displayState: MarkdownDisplayState?

    public init(
        displayLength: Int,
        storageLength: Int,
        displayState: MarkdownDisplayState? = nil
    ) {
        self.displayLength = max(0, displayLength)
        self.storageLength = max(0, storageLength)
        self.displayState = displayState
    }

    public func clampedDisplayRange(_ range: NSRange, fallback: NSRange? = nil) -> NSRange {
        clamped(range, length: displayLength, fallback: fallback)
    }

    public func clampedStorageRange(_ range: NSRange, fallback: NSRange? = nil) -> NSRange {
        clamped(range, length: storageLength, fallback: fallback)
    }

    public func storageSelection(forDisplayRange displayRange: NSRange) -> NSRange {
        let safeDisplayRange = clampedDisplayRange(displayRange)
        guard let displayState, displayState.mode == .wysiwyg else {
            return clampedStorageRange(safeDisplayRange)
        }
        return clampedStorageRange(displayState.storageRange(forDisplayRange: safeDisplayRange))
    }

    public func editorCompositionState(
        markedText: String,
        replacementDisplayRange: NSRange,
        markedSelection: NSRange
    ) -> EditorCompositionState {
        let replacementStorageRange = storageSelection(forDisplayRange: replacementDisplayRange)
        let effectiveDisplayState = displayState ?? MarkdownDisplayService.makeDisplayState(from: "", mode: .source)
        let replacementSelection = EditorSelection.storage(
            replacementStorageRange,
            displayState: effectiveDisplayState
        )
        let markedLength = (markedText as NSString).length
        return EditorCompositionState(
            markedText: markedText,
            replacementSelection: replacementSelection,
            markedSelection: clamped(markedSelection, length: markedLength)
        )
    }

    private func clamped(
        _ range: NSRange,
        length: Int,
        fallback: NSRange? = nil
    ) -> NSRange {
        guard range.location != NSNotFound,
              range.location >= 0 else {
            if let fallback {
                return clamped(fallback, length: length)
            }
            return NSRange(location: min(max(0, fallback?.location ?? 0), length), length: 0)
        }
        let location = min(max(0, range.location), length)
        guard range.length >= 0 else {
            return NSRange(location: location, length: 0)
        }
        let available = max(0, length - location)
        return NSRange(location: location, length: min(range.length, available))
    }
}
