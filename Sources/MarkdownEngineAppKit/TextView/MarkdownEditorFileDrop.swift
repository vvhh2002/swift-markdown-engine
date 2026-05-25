import AppKit
import Foundation

public enum MarkdownEditorFileDropOperation: Equatable {
    case copy
    case move
    case link
    case generic

    init(mask: NSDragOperation) {
        if mask.contains(.move) {
            self = .move
        } else if mask.contains(.link) {
            self = .link
        } else if mask.contains(.copy) {
            self = .copy
        } else {
            self = .generic
        }
    }

    var dragOperation: NSDragOperation {
        switch self {
        case .copy:
            return .copy
        case .move:
            return .move
        case .link:
            return .link
        case .generic:
            return .generic
        }
    }
}

public struct MarkdownEditorFileDropContext {
    public let urls: [URL]
    public let pasteboard: NSPasteboard
    public let proposedRange: NSRange
    public let operation: MarkdownEditorFileDropOperation

    public init(
        urls: [URL],
        pasteboard: NSPasteboard,
        proposedRange: NSRange,
        operation: MarkdownEditorFileDropOperation
    ) {
        self.urls = urls
        self.pasteboard = pasteboard
        self.proposedRange = proposedRange
        self.operation = operation
    }
}
