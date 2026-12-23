//
//  NativeTextView+PasteHandling.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//

import AppKit
import MarkdownEngineCore
import UniformTypeIdentifiers

extension NativeTextView {
    private static let sourcePasteFastPathUTF16Threshold = 4_096
    private static let sourcePasteFastPathLineThreshold = 80
    private static let wysiwygPasteSelectionFastPathUTF16Threshold = 4_096
    private static let wysiwygPasteSelectionFastPathLineThreshold = 80
    private static let markdownPasteboardTypes = MarkdownPasteRules.markdownPasteboardTypeIdentifiers
        .map { NSPasteboard.PasteboardType($0) }
    private static let htmlPasteboardTypes: [NSPasteboard.PasteboardType] = [
        .html,
        NSPasteboard.PasteboardType("public.html")
    ]
    private static let rtfPasteboardTypes: [NSPasteboard.PasteboardType] = [
        .rtf,
        NSPasteboard.PasteboardType("public.rtf")
    ]

    override func copy(_ sender: Any?) {
        if writeSelectionToPasteboard(mode: .automatic) { return }
        super.copy(sender)
    }

    override func cut(_ sender: Any?) {
        guard isEditable else {
            super.cut(sender)
            return
        }
        if writeSelectionToPasteboard(mode: .automatic) {
            insertText("", replacementRange: selectedRange())
            return
        }
        super.cut(sender)
    }

    override func paste(_ sender: Any?) {
        guard isEditable else {
            super.paste(sender)
            return
        }

        let pasteStart = CFAbsoluteTimeGetCurrent()
        let sourceMode = configuration.editingMode == .source
        if sourceMode {
            markdownEditorLogger.debug(
                "Source paste command begin. selection=(\(self.selectedRange().location, privacy: .public), \(self.selectedRange().length, privacy: .public)), textLength=\(self.currentTextLength(), privacy: .public)"
            )
        }
        if insertMarkdownContent(from: NSPasteboard.general, mode: .automatic) {
            if sourceMode {
                markSourcePasteDiagnostics("paste.override.end.handled")
                markdownEditorLogger.debug(
                    "Source paste command end. handled=true, totalMS=\(self.elapsedMilliseconds(since: pasteStart), privacy: .public), selection=(\(self.selectedRange().location, privacy: .public), \(self.selectedRange().length, privacy: .public)), textLength=\(self.currentTextLength(), privacy: .public)"
                )
            }
            return
        }

        if sourceMode {
            markSourcePasteDiagnostics("paste.override.fallbackPlainText")
        }
        pasteAsPlainText(sender)
        if sourceMode {
            markdownEditorLogger.debug(
                "Source paste command end. handled=false, totalMS=\(self.elapsedMilliseconds(since: pasteStart), privacy: .public), selection=(\(self.selectedRange().location, privacy: .public), \(self.selectedRange().length, privacy: .public)), textLength=\(self.currentTextLength(), privacy: .public)"
            )
        }
    }

    @objc func copyAsMarkdown(_ sender: Any?) {
        if writeSelectionToPasteboard(mode: .markdownSource) { return }
        super.copy(sender)
    }

    @objc func copyAsHTMLCode(_ sender: Any?) {
        if writeSelectionToPasteboard(mode: .htmlCode) { return }
        super.copy(sender)
    }

    @objc func copyWithoutThemeStyling(_ sender: Any?) {
        if writeSelectionToPasteboard(mode: .withoutThemeStyling) { return }
        super.copy(sender)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        guard isEditable else {
            super.pasteAsPlainText(sender)
            return
        }
        if insertMarkdownContent(from: NSPasteboard.general, mode: .plainText) { return }
        super.pasteAsPlainText(sender)
    }

    @objc func pasteAsMarkdownSource(_ sender: Any?) {
        guard isEditable else {
            super.paste(sender)
            return
        }
        if insertMarkdownContent(from: NSPasteboard.general, mode: .markdownSource) { return }
        super.paste(sender)
    }

    @objc func insertLocalImages(_ sender: Any?) {
        insertLocalImages(forceCopyToFolder: false)
    }

    @objc func copyImageToFolder(_ sender: Any?) {
        insertLocalImages(forceCopyToFolder: true)
    }

    private func insertLocalImages(forceCopyToFolder: Bool) {
        guard isEditable else { return }
        let panel = NSOpenPanel()
        panel.title = forceCopyToFolder ? "Copy Image to Folder" : "Insert Local Images"
        panel.prompt = "Insert"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK else { return }

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MarkdownInsertImages-\(UUID().uuidString)"))
        for url in panel.urls {
            pasteboard.clearContents()
            pasteboard.writeObjects([url as NSURL])
            if forceCopyToFolder {
                pasteboard.setString("copyToFolder", forType: NSPasteboard.PasteboardType("com.inchnote.imageInsertStrategy"))
            }
            guard let imageEmbed = onPasteImage?(pasteboard), !imageEmbed.isEmpty else { continue }
            insertBlockEmbed(imageEmbed)
        }
    }

    override func readSelection(from pasteboard: NSPasteboard) -> Bool {
        guard isEditable else {
            return super.readSelection(from: pasteboard)
        }
        if insertMarkdownContent(from: pasteboard, mode: .automatic) { return true }
        return super.readSelection(from: pasteboard)
    }

    override func readSelection(
        from pasteboard: NSPasteboard,
        type: NSPasteboard.PasteboardType
    ) -> Bool {
        guard isEditable else {
            return super.readSelection(from: pasteboard, type: type)
        }
        if insertMarkdownContent(from: pasteboard, mode: .automatic) { return true }
        return super.readSelection(from: pasteboard, type: type)
    }

    private func insertMarkdownContent(
        from pasteboard: NSPasteboard,
        mode: MarkdownClipboardPasteMode
    ) -> Bool {
        switch mode {
        case .automatic where configuration.editingMode == .source:
            return insertSourceContent(from: pasteboard)
        case .automatic:
            return insertWYSIWYGContent(from: pasteboard)
        case .plainText:
            return insertPlainTextContent(from: pasteboard)
        case .markdownSource:
            return insertMarkdownSourceContent(from: pasteboard)
        }
    }

    private func insertWYSIWYGContent(from pasteboard: NSPasteboard) -> Bool {
        if let imageEmbed = onPasteImage?(pasteboard), !imageEmbed.isEmpty {
            insertBlockEmbed(imageEmbed)
            return true
        }

        if let pasted = pasteboard.string(forType: .string),
           MarkdownPasteRules.looksLikeMarkdownSource(pasted) {
            markdownEditorLogger.debug(
                "WYSIWYG paste using markdown-looking plain string. length=\((pasted as NSString).length, privacy: .public)"
            )
            let didInsert = insertMarkdownText(pasted)
            if didInsert {
                armWYSIWYGPasteSelectionFastPathIfNeeded(for: pasted)
            }
            return didInsert
        }

        if let html = htmlString(from: pasteboard) {
            markdownEditorLogger.debug(
                "WYSIWYG paste converting HTML. length=\((html as NSString).length, privacy: .public)"
            )
            let markdown = MarkdownPasteRules.markdownText(fromHTML: html)
            if insertMarkdownText(markdown) {
                armWYSIWYGPasteSelectionFastPathIfNeeded(for: markdown)
                return true
            }
        }

        if let rtf = rtfData(from: pasteboard),
           let markdown = MarkdownPasteRules.markdownText(fromRTF: rtf),
           insertMarkdownText(markdown) {
            armWYSIWYGPasteSelectionFastPathIfNeeded(for: markdown)
            return true
        }

        if let markdown = explicitMarkdownString(from: pasteboard) {
            let didInsert = insertMarkdownText(markdown)
            if didInsert {
                armWYSIWYGPasteSelectionFastPathIfNeeded(for: markdown)
            }
            return didInsert
        }

        if let pasted = pasteboard.string(forType: .string) {
            let didInsert = insertMarkdownText(pasted)
            if didInsert {
                armWYSIWYGPasteSelectionFastPathIfNeeded(for: pasted)
            }
            return didInsert
        }

        if let fileText = textFromPastedFileURL(pasteboard: pasteboard) {
            let didInsert = insertMarkdownText(fileText)
            if didInsert {
                armWYSIWYGPasteSelectionFastPathIfNeeded(for: fileText)
            }
            return didInsert
        }

        return false
    }

    private func insertSourceContent(from pasteboard: NSPasteboard) -> Bool {
        let totalStart = CFAbsoluteTimeGetCurrent()
        let selection = selectedRange()
        let plainString = pasteboard.string(forType: .string)
        markSourcePasteDiagnostics("source.inspect")
        markdownEditorLogger.debug(
            "Source paste inspect. types=\(self.pasteboardTypeSummary(pasteboard), privacy: .public), plainLength=\(self.utf16Length(plainString), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public))"
        )

        let imageStart = CFAbsoluteTimeGetCurrent()
        if let imageEmbed = onPasteImage?(pasteboard), !imageEmbed.isEmpty {
            insertBlockEmbed(imageEmbed)
            markdownEditorLogger.debug(
                "Source paste branch=image. imageProbeMS=\(self.elapsedMilliseconds(since: imageStart), privacy: .public), totalMS=\(self.elapsedMilliseconds(since: totalStart), privacy: .public), embedLength=\((imageEmbed as NSString).length, privacy: .public)"
            )
            return true
        }
        let imageProbeMS = elapsedMilliseconds(since: imageStart)

        let explicitStart = CFAbsoluteTimeGetCurrent()
        if let markdown = explicitMarkdownString(from: pasteboard) {
            let lookupMS = elapsedMilliseconds(since: explicitStart)
            let insertStart = CFAbsoluteTimeGetCurrent()
            let didInsert = insertMarkdownText(markdown)
            markdownEditorLogger.debug(
                "Source paste branch=explicitMarkdown. imageProbeMS=\(imageProbeMS, privacy: .public), lookupMS=\(lookupMS, privacy: .public), insertMS=\(self.elapsedMilliseconds(since: insertStart), privacy: .public), totalMS=\(self.elapsedMilliseconds(since: totalStart), privacy: .public), markdownLength=\((markdown as NSString).length, privacy: .public), lineBreaks=\(self.lineBreakCount(markdown), privacy: .public), inserted=\(didInsert, privacy: .public)"
            )
            return didInsert
        }
        let explicitLookupMS = elapsedMilliseconds(since: explicitStart)

        if let pasted = plainString {
            let looksStart = CFAbsoluteTimeGetCurrent()
            let looksMarkdown = MarkdownPasteRules.looksLikeMarkdownSource(pasted)
            let looksMS = elapsedMilliseconds(since: looksStart)
            if looksMarkdown {
                let insertStart = CFAbsoluteTimeGetCurrent()
                markSourcePasteDiagnostics("source.branch.plainMarkdownString.insert.begin")
                let didInsert = insertMarkdownText(pasted)
                markSourcePasteDiagnostics("source.branch.plainMarkdownString.insert.end")
                markdownEditorLogger.debug(
                    "Source paste branch=plainMarkdownString. imageProbeMS=\(imageProbeMS, privacy: .public), explicitLookupMS=\(explicitLookupMS, privacy: .public), looksMS=\(looksMS, privacy: .public), insertMS=\(self.elapsedMilliseconds(since: insertStart), privacy: .public), totalMS=\(self.elapsedMilliseconds(since: totalStart), privacy: .public), plainLength=\((pasted as NSString).length, privacy: .public), lineBreaks=\(self.lineBreakCount(pasted), privacy: .public), inserted=\(didInsert, privacy: .public)"
                )
                return didInsert
            }
            markdownEditorLogger.debug(
                "Source paste plain string not markdown-looking. looksMS=\(looksMS, privacy: .public), plainLength=\((pasted as NSString).length, privacy: .public), lineBreaks=\(self.lineBreakCount(pasted), privacy: .public)"
            )
        }

        let htmlStart = CFAbsoluteTimeGetCurrent()
        if let html = htmlString(from: pasteboard) {
            let htmlReadMS = elapsedMilliseconds(since: htmlStart)
            let convertStart = CFAbsoluteTimeGetCurrent()
            let markdown = MarkdownPasteRules.markdownText(fromHTML: html)
            let convertMS = elapsedMilliseconds(since: convertStart)
            let insertStart = CFAbsoluteTimeGetCurrent()
            let didInsert = insertMarkdownText(markdown)
            markdownEditorLogger.debug(
                "Source paste branch=htmlConverted. htmlReadMS=\(htmlReadMS, privacy: .public), convertMS=\(convertMS, privacy: .public), insertMS=\(self.elapsedMilliseconds(since: insertStart), privacy: .public), totalMS=\(self.elapsedMilliseconds(since: totalStart), privacy: .public), htmlLength=\((html as NSString).length, privacy: .public), markdownLength=\((markdown as NSString).length, privacy: .public), lineBreaks=\(self.lineBreakCount(markdown), privacy: .public), inserted=\(didInsert, privacy: .public)"
            )
            if didInsert {
                return true
            }
        }
        let htmlProbeMS = elapsedMilliseconds(since: htmlStart)

        let rtfStart = CFAbsoluteTimeGetCurrent()
        if let rtf = rtfData(from: pasteboard),
           let markdown = MarkdownPasteRules.markdownText(fromRTF: rtf),
           insertMarkdownText(markdown) {
            markdownEditorLogger.debug(
                "Source paste branch=rtfConverted. htmlProbeMS=\(htmlProbeMS, privacy: .public), rtfMS=\(self.elapsedMilliseconds(since: rtfStart), privacy: .public), totalMS=\(self.elapsedMilliseconds(since: totalStart), privacy: .public), rtfBytes=\(rtf.count, privacy: .public), markdownLength=\((markdown as NSString).length, privacy: .public), lineBreaks=\(self.lineBreakCount(markdown), privacy: .public)"
            )
            return true
        }
        let rtfProbeMS = elapsedMilliseconds(since: rtfStart)

        let fileStart = CFAbsoluteTimeGetCurrent()
        if let fileText = textFromPastedFileURL(pasteboard: pasteboard) {
            let fileReadMS = elapsedMilliseconds(since: fileStart)
            let insertStart = CFAbsoluteTimeGetCurrent()
            let didInsert = insertMarkdownText(fileText)
            markdownEditorLogger.debug(
                "Source paste branch=fileText. fileReadMS=\(fileReadMS, privacy: .public), insertMS=\(self.elapsedMilliseconds(since: insertStart), privacy: .public), totalMS=\(self.elapsedMilliseconds(since: totalStart), privacy: .public), fileTextLength=\((fileText as NSString).length, privacy: .public), lineBreaks=\(self.lineBreakCount(fileText), privacy: .public), inserted=\(didInsert, privacy: .public)"
            )
            return didInsert
        }
        let fileProbeMS = elapsedMilliseconds(since: fileStart)

        if let pasted = plainString {
            let insertStart = CFAbsoluteTimeGetCurrent()
            let didInsert = insertMarkdownText(pasted)
            markdownEditorLogger.debug(
                "Source paste branch=plainStringFallback. rtfProbeMS=\(rtfProbeMS, privacy: .public), fileProbeMS=\(fileProbeMS, privacy: .public), insertMS=\(self.elapsedMilliseconds(since: insertStart), privacy: .public), totalMS=\(self.elapsedMilliseconds(since: totalStart), privacy: .public), plainLength=\((pasted as NSString).length, privacy: .public), lineBreaks=\(self.lineBreakCount(pasted), privacy: .public), inserted=\(didInsert, privacy: .public)"
            )
            return didInsert
        }

        markdownEditorLogger.debug(
            "Source paste branch=none. imageProbeMS=\(imageProbeMS, privacy: .public), explicitLookupMS=\(explicitLookupMS, privacy: .public), htmlProbeMS=\(htmlProbeMS, privacy: .public), rtfProbeMS=\(rtfProbeMS, privacy: .public), fileProbeMS=\(fileProbeMS, privacy: .public), totalMS=\(self.elapsedMilliseconds(since: totalStart), privacy: .public)"
        )
        return false
    }

    private func insertMarkdownSourceContent(from pasteboard: NSPasteboard) -> Bool {
        if let markdown = explicitMarkdownString(from: pasteboard) {
            return insertMarkdownText(markdown)
        }

        if let pasted = pasteboard.string(forType: .string),
           MarkdownPasteRules.looksLikeMarkdownSource(pasted) {
            return insertMarkdownText(pasted)
        }

        if let html = htmlString(from: pasteboard) {
            let markdown = MarkdownPasteRules.markdownText(fromHTML: html)
            if insertMarkdownText(markdown) {
                return true
            }
        }

        if let rtf = rtfData(from: pasteboard),
           let markdown = MarkdownPasteRules.markdownText(fromRTF: rtf),
           insertMarkdownText(markdown) {
            return true
        }

        if let fileText = textFromPastedFileURL(pasteboard: pasteboard) {
            return insertMarkdownText(fileText)
        }

        if let pasted = pasteboard.string(forType: .string) {
            return insertMarkdownText(pasted)
        }

        return false
    }

    private func insertPlainTextContent(from pasteboard: NSPasteboard) -> Bool {
        if let pasted = pasteboard.string(forType: .string) {
            return insertMarkdownText(pasted)
        }

        if let rtf = rtfData(from: pasteboard),
           let text = plainText(fromRTF: rtf) {
            return insertMarkdownText(text)
        }

        if let html = htmlString(from: pasteboard) {
            let visible = MarkdownPasteRules.visiblePlainText(
                fromMarkdown: MarkdownPasteRules.markdownText(fromHTML: html)
            )
            return insertMarkdownText(visible)
        }

        if let fileText = textFromPastedFileURL(pasteboard: pasteboard) {
            return insertMarkdownText(fileText)
        }

        return false
    }

    private func insertMarkdownText(_ text: String) -> Bool {
        let sanitized = MarkdownPasteRules.sanitizedText(text)
        guard !sanitized.isEmpty else { return false }
        if shouldUseSourcePasteFastPath(for: sanitized) {
            let replacementRange = selectedRange()
            let context = SourcePasteFastPathContext(
                replacementRange: replacementRange,
                replacementLength: (sanitized as NSString).length,
                lineBreakCount: sanitized.reduce(0) { $0 + ($1 == "\n" ? 1 : 0) }
            )
            beginSourcePasteDiagnostics(
                replacementLength: context.replacementLength,
                lineBreakCount: context.lineBreakCount,
                replacementRange: replacementRange
            )
            markSourcePasteDiagnostics("fastPath.armed")
            markdownEditorLogger.debug(
                "Source paste fast path armed. replacement=(\(replacementRange.location, privacy: .public), \(replacementRange.length, privacy: .public)), replacementLength=\(context.replacementLength, privacy: .public), lineBreaks=\(context.lineBreakCount, privacy: .public)"
            )
            let directStart = CFAbsoluteTimeGetCurrent()
            markSourcePasteDiagnostics("fastPath.direct.begin")
            if let coordinator = delegate as? NativeTextViewCoordinator,
               coordinator.applySourcePasteFastPathEdit(
                    textView: self,
                    affectedDisplayRange: replacementRange,
                    replacement: sanitized,
                    context: context
               ) {
                markSourcePasteDiagnostics("fastPath.direct.end")
                markdownEditorLogger.debug(
                    "Source paste fast path direct applied. totalMS=\(self.elapsedMilliseconds(since: directStart), privacy: .public), replacementLength=\(context.replacementLength, privacy: .public), lineBreaks=\(context.lineBreakCount, privacy: .public)"
                )
                return true
            }
            markSourcePasteDiagnostics("fastPath.insertTextFallback.begin")
            markdownEditorLogger.debug(
                "Source paste fast path direct unavailable; falling back to insertText"
            )
            pendingSourcePasteFastPath = context
            insertText(sanitized, replacementRange: replacementRange)
            if pendingSourcePasteFastPath?.replacementRange == replacementRange {
                pendingSourcePasteFastPath = nil
            }
            markSourcePasteDiagnostics("fastPath.insertTextFallback.end")
            return true
        }
        let treatsAsMarkdownSourcePaste = configuration.editingMode == .wysiwyg
            && MarkdownPasteRules.looksLikeMarkdownSource(sanitized)
        if treatsAsMarkdownSourcePaste {
            isApplyingWYSIWYGMarkdownSourcePaste = true
        }
        defer {
            if treatsAsMarkdownSourcePaste {
                isApplyingWYSIWYGMarkdownSourcePaste = false
            }
        }
        insertText(sanitized, replacementRange: selectedRange())
        return true
    }

    private func shouldUseSourcePasteFastPath(for text: String) -> Bool {
        guard configuration.editingMode == .source else { return false }
        let length = (text as NSString).length
        if length >= Self.sourcePasteFastPathUTF16Threshold { return true }
        return text.reduce(0) { $0 + ($1 == "\n" ? 1 : 0) } >= Self.sourcePasteFastPathLineThreshold
    }

    private func armWYSIWYGPasteSelectionFastPathIfNeeded(for text: String) {
        guard configuration.editingMode == .wysiwyg else { return }
        let sanitized = MarkdownPasteRules.sanitizedText(text)
        let length = (sanitized as NSString).length
        let lineBreakCount = sanitized.reduce(0) { $0 + ($1 == "\n" ? 1 : 0) }
        guard length >= Self.wysiwygPasteSelectionFastPathUTF16Threshold
                || lineBreakCount >= Self.wysiwygPasteSelectionFastPathLineThreshold else {
            return
        }

        suppressPointerStaticClickCorrectionUntil = Date().addingTimeInterval(30.0)
        (delegate as? NativeTextViewCoordinator)?.armWYSIWYGPasteSelectionFastPath(
            textView: self,
            replacementLength: length,
            lineBreakCount: lineBreakCount
        )
    }

    private func insertBlockEmbed(_ embed: String) {
        let sel = selectedRange()
        let nsText = string as NSString
        var prefix = ""
        var suffix = ""
        if sel.location > 0, nsText.character(at: sel.location - 1) != 0x0A {
            prefix = "\n"
        }
        let afterLocation = sel.location + sel.length
        if afterLocation < nsText.length, nsText.character(at: afterLocation) != 0x0A {
            suffix = "\n"
        }
        insertText(prefix + embed + suffix, replacementRange: sel)
    }

    private func writeSelectionToPasteboard(mode: MarkdownClipboardCopyMode) -> Bool {
        guard let markdown = selectedMarkdownSource(), !markdown.isEmpty else { return false }
        let html = MarkdownPasteRules.clipboardHTML(
            fromMarkdown: markdown,
            style: mode == .withoutThemeStyling ? .withoutThemeStyling : .semantic
        )
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        switch mode {
        case .markdownSource:
            pasteboard.setString(markdown, forType: .string)
            for type in Self.markdownPasteboardTypes {
                pasteboard.setString(markdown, forType: type)
            }
        case .htmlCode:
            pasteboard.setString(html, forType: .string)
            pasteboard.setString(html, forType: .html)
        case .automatic, .withoutThemeStyling:
            let visibleText = configuration.editingMode == .source
                ? markdown
                : MarkdownPasteRules.visiblePlainText(fromMarkdown: markdown)
            pasteboard.setString(visibleText, forType: .string)
            pasteboard.setString(html, forType: .html)
            if let rtf = rtfData(fromHTML: html) {
                pasteboard.setData(rtf, forType: .rtf)
            }
            for type in Self.markdownPasteboardTypes {
                pasteboard.setString(markdown, forType: type)
            }
        }
        return true
    }

    private func selectedVisibleText() -> String? {
        let displayRange = selectedRange()
        guard displayRange.location != NSNotFound, displayRange.length > 0 else { return nil }
        let nsDisplay = string as NSString
        guard displayRange.location >= 0,
              displayRange.location < nsDisplay.length else { return nil }
        let safeLength = min(displayRange.length, nsDisplay.length - displayRange.location)
        guard safeLength > 0 else { return nil }
        return nsDisplay.substring(with: NSRange(location: displayRange.location, length: safeLength))
    }

    private func selectedMarkdownSource() -> String? {
        let displayRange = selectedRange()
        guard displayRange.location != NSNotFound, displayRange.length > 0 else { return nil }
        if let source = markdownClipboardSourceProvider?(displayRange, string), !source.isEmpty {
            return source
        }
        let sourceText: String
        let sourceRange: NSRange
        if let coordinator = delegate as? NativeTextViewCoordinator,
           let displayState = coordinator.displayState {
            sourceText = coordinator.editorSession.state.sourceText
            let displayLength = (string as NSString).length
            if displayRange.location == 0, NSMaxRange(displayRange) >= displayLength {
                return sourceText
            }
            sourceRange = displayState.storageRange(forDisplayRange: displayRange)
        } else {
            sourceText = string
            sourceRange = displayRange
        }
        let nsSource = sourceText as NSString
        guard sourceRange.location >= 0,
              sourceRange.location < nsSource.length else { return nil }
        let safeLength = min(sourceRange.length, nsSource.length - sourceRange.location)
        guard safeLength > 0 else { return nil }
        return nsSource.substring(with: NSRange(location: sourceRange.location, length: safeLength))
    }

    private func explicitMarkdownString(from pasteboard: NSPasteboard) -> String? {
        for type in Self.markdownPasteboardTypes {
            if let markdown = pasteboard.string(forType: type), !markdown.isEmpty {
                return markdown
            }
        }
        return nil
    }

    private func pasteboardTypeSummary(_ pasteboard: NSPasteboard) -> String {
        let typeNames = pasteboard.types?.map(\.rawValue) ?? []
        guard !typeNames.isEmpty else { return "none" }
        let shown = typeNames.prefix(12).joined(separator: "|")
        if typeNames.count > 12 {
            return "\(shown)|+\(typeNames.count - 12)"
        }
        return shown
    }

    private func utf16Length(_ text: String?) -> Int {
        guard let text else { return -1 }
        return (text as NSString).length
    }

    private func lineBreakCount(_ text: String) -> Int {
        text.reduce(0) { $0 + ($1 == "\n" ? 1 : 0) }
    }

    private func elapsedMilliseconds(since start: CFAbsoluteTime) -> Double {
        (CFAbsoluteTimeGetCurrent() - start) * 1_000
    }

    private func htmlString(from pasteboard: NSPasteboard) -> String? {
        for type in Self.htmlPasteboardTypes {
            if let html = pasteboard.string(forType: type), !html.isEmpty {
                return html
            }
            if let data = pasteboard.data(forType: type), !data.isEmpty {
                if let html = String(data: data, encoding: .utf8), !html.isEmpty {
                    return html
                }
                if let html = String(data: data, encoding: .utf16), !html.isEmpty {
                    return html
                }
            }
        }
        return nil
    }

    private func rtfData(from pasteboard: NSPasteboard) -> Data? {
        for type in Self.rtfPasteboardTypes {
            if let data = pasteboard.data(forType: type), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    private func rtfData(fromHTML html: String) -> Data? {
        guard let data = html.data(using: .utf8),
              let attributed = try? NSAttributedString(
                data: data,
                options: [
                    .documentType: NSAttributedString.DocumentType.html,
                    .characterEncoding: String.Encoding.utf8.rawValue
                ],
                documentAttributes: nil
              ) else {
            return nil
        }
        return try? attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
    }

    private func plainText(fromRTF data: Data) -> String? {
        guard let attributed = try? NSAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        ) else {
            return nil
        }
        return attributed.string
    }

    /// Reads the textual content of a pasted markdown/text file URL — the
    /// fallback that makes iOS Universal Clipboard pastes useful.
    private func textFromPastedFileURL(pasteboard: NSPasteboard) -> String? {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []
        for url in urls where url.isFileURL {
            guard MarkdownPasteRules.pastableTextExtensions.contains(url.pathExtension.lowercased()) else { continue }
            if let s = try? String(contentsOf: url, encoding: .utf8) { return s }
            if let s = try? String(contentsOf: url) { return s }
        }
        return nil
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)) {
            let pasteboard = NSPasteboard.general
            if PasteboardImageReader.canPasteImage(from: pasteboard) { return true }
            if explicitMarkdownString(from: pasteboard) != nil { return true }
            if htmlString(from: pasteboard) != nil { return true }
            if rtfData(from: pasteboard) != nil { return true }
            if textFromPastedFileURL(pasteboard: pasteboard) != nil { return true }
        }
        return super.validateUserInterfaceItem(item)
    }
}

extension NativeTextViewCoordinator {
    func markdownSourceForClipboard(displayRange: NSRange, displayText: String) -> String? {
        guard displayRange.location != NSNotFound, displayRange.length > 0 else { return nil }
        let sourceText: String
        let sourceRange: NSRange
        let selectsAll = displayRange.location == 0 && NSMaxRange(displayRange) >= displayText.utf16.count
        if let batch = pendingPlainTypingBatch, batch.currentDisplayText == displayText {
            sourceText = batch.currentSourceText
            if selectsAll { return sourceText }
            guard let range = batch.storageRange(forPendingDisplayRange: displayRange) else { return nil }
            sourceRange = range
        } else if let displayState {
            sourceText = displayState.storage
            if selectsAll { return sourceText }
            sourceRange = displayState.storageRange(forDisplayRange: displayRange)
        } else {
            sourceText = displayText
            sourceRange = displayRange
        }
        let nsSource = sourceText as NSString
        guard sourceRange.location >= 0,
              sourceRange.location < nsSource.length else { return nil }
        let safeLength = min(sourceRange.length, nsSource.length - sourceRange.location)
        guard safeLength > 0 else { return nil }
        return nsSource.substring(with: NSRange(location: sourceRange.location, length: safeLength))
    }
}

public extension MarkdownPasteRules {
    static func markdownText(fromRTF data: Data) -> String? {
        guard let attributed = try? NSAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        ) else {
            return nil
        }
        return MarkdownAttributedStringPasteConverter(attributed: attributed).render()
    }
}

private struct MarkdownAttributedStringPasteConverter {
    let attributed: NSAttributedString

    func render() -> String {
        let nsString = attributed.string as NSString
        var paragraphs: [String] = []
        var location = 0
        while location < nsString.length {
            let paragraphRange = nsString.paragraphRange(for: NSRange(location: location, length: 0))
            let lineText = nsString.substring(with: paragraphRange)
                .trimmingCharacters(in: .newlines)
            if lineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                location = NSMaxRange(paragraphRange)
                continue
            }

            let contentRange = NSRange(location: paragraphRange.location, length: (lineText as NSString).length)
            let headingLevel = headingLevel(for: contentRange)
            if let headingLevel {
                paragraphs.append("\(String(repeating: "#", count: headingLevel)) \(lineText.trimmingCharacters(in: .whitespacesAndNewlines))")
            } else {
                paragraphs.append(inlineMarkdown(in: contentRange))
            }
            location = NSMaxRange(paragraphRange)
        }

        if paragraphs.isEmpty {
            return attributed.string
        }
        return paragraphs.joined(separator: "\n\n")
    }

    private func headingLevel(for range: NSRange) -> Int? {
        var maxFontSize: CGFloat = 0
        var hasBold = false
        attributed.enumerateAttributes(in: range, options: []) { attributes, _, _ in
            guard let font = attributes[.font] as? NSFont else { return }
            maxFontSize = max(maxFontSize, font.pointSize)
            hasBold = hasBold || font.isMarkdownBold
        }
        guard hasBold, maxFontSize >= 18 else { return nil }
        if maxFontSize >= 28 { return 1 }
        if maxFontSize >= 23 { return 2 }
        return 3
    }

    private func inlineMarkdown(in range: NSRange) -> String {
        var output = ""
        attributed.enumerateAttributes(in: range, options: []) { attributes, effectiveRange, _ in
            var text = (attributed.string as NSString).substring(with: effectiveRange)
            guard !text.isEmpty else { return }
            text = text.replacingOccurrences(of: "\n", with: "")
            let font = attributes[.font] as? NSFont
            let link = attributes[.link]
            let isCode = font?.isMarkdownMonospaced == true
            let isBold = font?.isMarkdownBold == true
            let isItalic = font?.isMarkdownItalic == true

            if isCode {
                let marker = text.contains("`") ? "``" : "`"
                text = marker + text + marker
            } else {
                if isBold {
                    text = "**\(text)**"
                }
                if isItalic {
                    text = "*\(text)*"
                }
            }

            if let url = link as? URL {
                text = "[\(text)](\(url.absoluteString))"
            } else if let urlString = link as? String, !urlString.isEmpty {
                text = "[\(text)](\(urlString))"
            }
            output += text
        }
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension NSFont {
    var isMarkdownBold: Bool {
        NSFontManager.shared.traits(of: self).contains(.boldFontMask)
    }

    var isMarkdownItalic: Bool {
        NSFontManager.shared.traits(of: self).contains(.italicFontMask)
    }

    var isMarkdownMonospaced: Bool {
        let name = fontName.lowercased()
        return name.contains("mono") || name.contains("menlo") || name.contains("courier") || name.contains("code")
    }
}
