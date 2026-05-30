import AppKit

extension NativeTextView {
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canHandleFileDrop(sender) else {
            return super.draggingEntered(sender)
        }
        return MarkdownEditorFileDropOperation(mask: sender.draggingSourceOperationMask).dragOperation
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canHandleFileDrop(sender) else {
            return super.draggingUpdated(sender)
        }
        return MarkdownEditorFileDropOperation(mask: sender.draggingSourceOperationMask).dragOperation
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard canHandleFileDrop(sender) else {
            return super.prepareForDragOperation(sender)
        }
        return true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard isEditable,
              let onFileDrop,
              let urls = fileDropURLs(from: sender.draggingPasteboard),
              !urls.isEmpty
        else {
            return super.performDragOperation(sender)
        }

        let context = MarkdownEditorFileDropContext(
            urls: urls,
            pasteboard: sender.draggingPasteboard,
            proposedRange: fileDropInsertionRange(for: sender),
            operation: MarkdownEditorFileDropOperation(mask: sender.draggingSourceOperationMask)
        )
        guard let snippet = onFileDrop(context) else { return false }
        return insertFileDropSnippet(snippet, at: context.proposedRange)
    }

    func insertFileDropSnippet(_ snippet: String, at proposedRange: NSRange) -> Bool {
        guard !snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }

        let range = clampedRange(proposedRange)
        window?.makeFirstResponder(self)
        setSelectedRangeIfNeeded(range)
        insertText(snippet, replacementRange: range)
        return true
    }

    private func canHandleFileDrop(_ sender: NSDraggingInfo) -> Bool {
        guard isEditable, onFileDrop != nil else { return false }
        return fileDropURLs(from: sender.draggingPasteboard)?.isEmpty == false
    }

    private func fileDropInsertionRange(for sender: NSDraggingInfo) -> NSRange {
        let point = convert(sender.draggingLocation, from: nil)
        let location = characterIndexForInsertion(at: point)
        let textLength = (string as NSString).length
        return NSRange(location: min(max(0, location), textLength), length: 0)
    }

    private func fileDropURLs(from pasteboard: NSPasteboard) -> [URL]? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
           !urls.isEmpty {
            return urls
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [NSURL],
           !urls.isEmpty {
            return urls.map { $0 as URL }
        }

        let fileURLType = NSPasteboard.PasteboardType.fileURL
        if let string = pasteboard.string(forType: fileURLType),
           let url = URL(string: string),
           url.isFileURL {
            return [url]
        }

        return nil
    }

    private func clampedRange(_ range: NSRange) -> NSRange {
        let length = (string as NSString).length
        let location = min(max(0, range.location), length)
        let remaining = max(0, length - location)
        return NSRange(location: location, length: min(max(0, range.length), remaining))
    }
}
