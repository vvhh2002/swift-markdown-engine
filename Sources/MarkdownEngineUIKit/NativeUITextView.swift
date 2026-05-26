#if canImport(UIKit)
import UIKit
import MarkdownEngineCore
import OSLog

private let markdownEditorUIKitLogger = Logger(
    subsystem: "MarkdownEngineUIKit",
    category: "EditorState"
)

public final class NativeUITextView: UITextView {
    private enum SourcePreviewContainerDrawPass {
        case fill
        case stroke
    }

    static let caretCenteringDebugNotification = Notification.Name("MarkdownEngineCaretCenteringDebug")
    static let editorDebugNotification = Notification.Name("MarkdownEngineEditorDebug")
    static let keyboardDebugNotification = Notification.Name("MarkdownEngineKeyboardDebug")

    public var markdownConfiguration: MarkdownEditorConfiguration = .default
    public var baseMarkdownFont: UIFont = .preferredFont(forTextStyle: .body)
    public var isRestylingMarkdown = false
    public var performMarkdownBacktab: (() -> Void)?
    public var performCoreUndo: (() -> Bool)?
    public var performCoreRedo: (() -> Bool)?
    public var performTableEdit: ((MarkdownTableEditCommand) -> Bool)?
    public var applyCorePasteEdit: ((MarkdownTextEdit) -> Bool)?
    public var onPasteImage: ((UIPasteboard) -> String?)?
    public var markdownClipboardSourceProvider: ((NSRange, String) -> String?)?
    public var onColorAppearanceChange: (() -> Void)?
    public var onRenderedViewportChange: ((String) -> Void)?
    public var handleVerticalArrowKey: ((UIKeyboardHIDUsage) -> Bool)?
    public var centersSelectionAfterEdit = true
    private var managedCaretCenteringBottomInset: CGFloat = 0
    private var managedKeyboardAvoidanceBottomInset: CGFloat = 0
    private var lastDrawingInvalidationBounds: CGRect = .null
    private(set) var drawingInvalidationGeneration = 0
    private var scheduledRevealGeneration = 0
    private var verticalArrowRepeatTask: Task<Void, Never>?
    private var verticalArrowRepeatKeyCode: UIKeyboardHIDUsage?
    private var keyboardObserverTokens: [NSObjectProtocol] = []
    private var lineNumberGutterView: MarkdownLineNumberGutterView?
    private lazy var textKit2LayoutBridge = UIKitTextKit2LayoutBridge(textView: self)

    var markdownLayoutBridge: MarkdownTextLayoutBridge {
        textKit2LayoutBridge
    }

    public override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        subscribeToKeyboardNotifications()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        subscribeToKeyboardNotifications()
    }

    deinit {
        verticalArrowRepeatTask?.cancel()
        unsubscribeFromKeyboardNotifications()
    }

    public override var bounds: CGRect {
        didSet {
            invalidateRenderedMarkdownIfViewportChanged(reason: "boundsChanged")
        }
    }

    public override var contentOffset: CGPoint {
        didSet {
            invalidateRenderedMarkdownIfViewportChanged(reason: "contentOffsetChanged")
            updateLineNumberGutterFrame()
        }
    }

    public override var keyCommands: [UIKeyCommand]? {
        var commands = super.keyCommands ?? []
        if shouldInstallVerticalArrowKeyCommands {
            commands.insert(contentsOf: [
                markdownPriorityKeyCommand(
                    input: UIKeyCommand.inputUpArrow,
                    action: #selector(handleMarkdownUpArrowCommand(_:))
                ),
                markdownPriorityKeyCommand(
                    input: UIKeyCommand.inputDownArrow,
                    action: #selector(handleMarkdownDownArrowCommand(_:))
                )
            ], at: 0)
        }
        commands.append(UIKeyCommand(
            input: "\t",
            modifierFlags: [.shift],
            action: #selector(handleMarkdownBacktabCommand(_:))
        ))
        commands.append(UIKeyCommand(
            input: "z",
            modifierFlags: [.command],
            action: #selector(handleMarkdownUndoCommand(_:))
        ))
        commands.append(UIKeyCommand(
            input: "z",
            modifierFlags: [.command, .shift],
            action: #selector(handleMarkdownRedoCommand(_:))
        ))
        commands.append(markdownPriorityKeyCommand(
            input: "\r",
            modifierFlags: [.command],
            action: #selector(handleMarkdownInsertTableRowBelowCommand(_:))
        ))
        commands.append(markdownPriorityKeyCommand(
            input: "\r",
            modifierFlags: [.control],
            action: #selector(handleMarkdownInsertTableRowBelowCommand(_:))
        ))
        commands.append(markdownPriorityKeyCommand(
            input: "\u{8}",
            modifierFlags: [.command, .shift],
            action: #selector(handleMarkdownDeleteTableRowCommand(_:))
        ))
        commands.append(markdownPriorityKeyCommand(
            input: "\u{8}",
            modifierFlags: [.control, .shift],
            action: #selector(handleMarkdownDeleteTableRowCommand(_:))
        ))
        return commands
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let layoutWidthChanged = applyMarkdownTextLayoutPolicy()
        updateCaretCenteringBottomInset()
        invalidateRenderedMarkdownIfViewportChanged(reason: layoutWidthChanged ? "layoutWidthChanged" : "layoutSubviews")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            subscribeToKeyboardNotifications()
        } else {
            setManagedKeyboardAvoidanceBottomInset(0, reason: "windowDetached")
        }
    }

    public func markdownCompletions(forPartialWordRange range: NSRange) -> [String] {
        let nsText = textStorage.string as NSString
        let safeRange = CaretRevealPlanner.clampedRange(range, documentLength: nsText.length)
        let context = MarkdownCompletionContext.make(
            text: textStorage.string,
            selectedRange: selectedRange,
            partialWordRange: safeRange
        )
        return markdownConfiguration.services.completions.completions(for: context)
    }

    @discardableResult
    func applyMarkdownTextLayoutPolicy() -> Bool {
        let policy = markdownConfiguration.core.textLayout
        let wraps = policy.lineWrapping == .wrap
        let previousContainerWidth = textContainer.size.width
        textContainer.widthTracksTextView = wraps
        if wraps {
            let targetWidth = max(
                1,
                bounds.width - textContainerInset.left - textContainerInset.right
            )
            if abs(textContainer.size.width - targetWidth) > 0.5 {
                textContainer.size = CGSize(width: targetWidth, height: CGFloat.greatestFiniteMagnitude)
            }
            alwaysBounceHorizontal = false
            showsHorizontalScrollIndicator = false
        } else {
            let targetWidth = max(bounds.width, 20_000)
            if abs(textContainer.size.width - targetWidth) > 0.5 {
                textContainer.size = CGSize(width: targetWidth, height: CGFloat.greatestFiniteMagnitude)
            }
            alwaysBounceHorizontal = true
            showsHorizontalScrollIndicator = true
        }

        applyLineNumberGutter(policy: policy)
        return abs(textContainer.size.width - previousContainerWidth) > 0.5
    }

    private func applyLineNumberGutter(policy: TextLayoutPolicy) {
        guard policy.showsLineNumbers else {
            lineNumberGutterView?.removeFromSuperview()
            lineNumberGutterView = nil
            return
        }

        let gutter = lineNumberGutterView ?? {
            let view = MarkdownLineNumberGutterView()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
            view.textView = self
            addSubview(view)
            lineNumberGutterView = view
            return view
        }()
        updateLineNumberGutterFrame(width: max(28, policy.lineNumberGutterWidth))
        bringSubviewToFront(gutter)
        gutter.setNeedsDisplay()
    }

    private func updateLineNumberGutterFrame(width: CGFloat? = nil) {
        guard let gutter = lineNumberGutterView else {
            return
        }
        let resolvedWidth = width ?? gutter.bounds.width
        gutter.frame = CGRect(
            x: contentOffset.x,
            y: contentOffset.y,
            width: resolvedWidth,
            height: bounds.height
        )
        gutter.setNeedsDisplay()
    }

    @objc private func handleMarkdownBacktabCommand(_ command: UIKeyCommand) {
        performMarkdownBacktab?()
    }

    @objc private func handleMarkdownUndoCommand(_ command: UIKeyCommand) {
        if performCoreUndo?() != true {
            undoManager?.undo()
        }
    }

    @objc private func handleMarkdownRedoCommand(_ command: UIKeyCommand) {
        if performCoreRedo?() != true {
            undoManager?.redo()
        }
    }

    @objc private func handleMarkdownInsertTableRowBelowCommand(_ command: UIKeyCommand) {
        _ = performTableEdit?(.insertRowBelow)
    }

    @objc private func handleMarkdownDeleteTableRowCommand(_ command: UIKeyCommand) {
        _ = performTableEdit?(.deleteRow)
    }

    @objc private func handleMarkdownUpArrowCommand(_ command: UIKeyCommand) {
        handleVerticalArrowKeyCommand(.keyboardUpArrow)
    }

    @objc private func handleMarkdownDownArrowCommand(_ command: UIKeyCommand) {
        handleVerticalArrowKeyCommand(.keyboardDownArrow)
    }

    public override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if handleVerticalArrowPresses(presses, source: "pressesBegan", startsRepeat: true) {
            return
        }
        super.pressesBegan(presses, with: event)
    }

    public override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if handleVerticalArrowPresses(presses, source: "pressesChanged", startsRepeat: false) {
            return
        }
        super.pressesChanged(presses, with: event)
    }

    public override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if let keyCode = verticalArrowKeyCode(in: presses) {
            stopVerticalArrowRepeat(source: "pressesEnded", keyCode: keyCode)
            return
        }
        super.pressesEnded(presses, with: event)
    }

    public override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if let keyCode = verticalArrowKeyCode(in: presses) {
            stopVerticalArrowRepeat(source: "pressesCancelled", keyCode: keyCode)
            return
        }
        super.pressesCancelled(presses, with: event)
    }

    public override func draw(_ rect: CGRect) {
        drawCodeBlockBackgrounds(in: rect)
        drawSourcePreviewContainers(in: rect, pass: .fill)
        drawTableBackgrounds(in: rect)
        super.draw(rect)
        drawHorizontalRules(in: rect)
        drawBlockQuoteBars(in: rect)
        drawTableBorders(in: rect)
        drawSourcePreviewContainers(in: rect, pass: .stroke)
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard let previousTraitCollection,
              previousTraitCollection.hasDifferentColorAppearance(comparedTo: traitCollection) else {
            return
        }
        onColorAppearanceChange?()
    }

    private func verticalArrowKeyCode(in presses: Set<UIPress>) -> UIKeyboardHIDUsage? {
        guard presses.count == 1,
              let key = presses.first?.key,
              key.modifierFlags.isEmpty else {
            return nil
        }
        switch key.keyCode {
        case .keyboardUpArrow, .keyboardDownArrow:
            return key.keyCode
        default:
            return nil
        }
    }

    private func handleVerticalArrowPresses(
        _ presses: Set<UIPress>,
        source: String,
        startsRepeat: Bool
    ) -> Bool {
        guard let keyCode = verticalArrowKeyCode(in: presses) else { return false }
        if !startsRepeat,
           verticalArrowRepeatTask != nil,
           verticalArrowRepeatKeyCode == keyCode {
            publishKeyboardDebug(source: source, keyCode: keyCode, handled: true)
            return true
        }

        let step = performVerticalArrowStep(keyCode)
        publishKeyboardDebug(source: source, keyCode: keyCode, handled: step.handled)
        if step.handled, startsRepeat, !step.shouldStopRepeat {
            startVerticalArrowRepeat(keyCode: keyCode)
        }
        return step.handled
    }

    private var shouldInstallVerticalArrowKeyCommands: Bool {
        markdownConfiguration.core.editingMode == .wysiwyg
            && markedTextRange == nil
            && selectedRange.length == 0
            && handleVerticalArrowKey != nil
    }

    private func markdownPriorityKeyCommand(
        input: String,
        modifierFlags: UIKeyModifierFlags = [],
        action: Selector
    ) -> UIKeyCommand {
        let command = UIKeyCommand(input: input, modifierFlags: modifierFlags, action: action)
        command.wantsPriorityOverSystemBehavior = true
        return command
    }

    private func handleVerticalArrowKeyCommand(_ keyCode: UIKeyboardHIDUsage) {
        let step = performVerticalArrowStep(keyCode)
        publishKeyboardDebug(source: "keyCommand", keyCode: keyCode, handled: step.handled)
    }

    func simulateVerticalArrowHoldForAutomation(
        keyCode: UIKeyboardHIDUsage,
        repeatCount: Int,
        initialDelay: TimeInterval = 0.01,
        interval: TimeInterval = 0.01,
        completion: @escaping (Int) -> Void
    ) {
        stopVerticalArrowRepeat(source: "simulateHoldReset", keyCode: keyCode, publish: false)
        let boundedRepeatCount = max(1, min(repeatCount, 100))
        let initialStep = performVerticalArrowStep(keyCode)
        publishKeyboardDebug(
            source: "simulateHoldInitial",
            keyCode: keyCode,
            handled: initialStep.handled,
            repeatCount: initialStep.handled ? 1 : 0
        )
        guard initialStep.handled else {
            completion(0)
            return
        }
        guard boundedRepeatCount > 1, !initialStep.shouldStopRepeat else {
            completion(1)
            return
        }
        startVerticalArrowRepeat(
            keyCode: keyCode,
            initialDelay: initialDelay,
            interval: interval,
            maximumRepeatCount: boundedRepeatCount - 1
        ) { handledRepeatCount in
            completion(1 + handledRepeatCount)
        }
    }

    func simulateKeyboardAvoidanceForAutomation(bottomInset: CGFloat) {
        setManagedKeyboardAvoidanceBottomInset(
            bottomInset,
            reason: "simulatedKeyboardAvoidance",
            duration: 0
        )
    }

    private func startVerticalArrowRepeat(
        keyCode: UIKeyboardHIDUsage,
        initialDelay: TimeInterval = 0.32,
        interval: TimeInterval = 0.055,
        maximumRepeatCount: Int? = nil,
        completion: ((Int) -> Void)? = nil
    ) {
        if maximumRepeatCount == nil,
           verticalArrowRepeatTask != nil,
           verticalArrowRepeatKeyCode == keyCode {
            return
        }

        stopVerticalArrowRepeat(source: "repeatRestart", keyCode: keyCode, publish: false)
        verticalArrowRepeatKeyCode = keyCode
        publishKeyboardDebug(source: "repeatStarted", keyCode: keyCode, handled: true)

        verticalArrowRepeatTask = Task { @MainActor [weak self] in
            let initialDelayNanos = Self.nanoseconds(for: initialDelay)
            if initialDelayNanos > 0 {
                try? await Task.sleep(nanoseconds: initialDelayNanos)
            }

            var handledCount = 0
            while !Task.isCancelled {
                guard let self, self.verticalArrowRepeatKeyCode == keyCode else { return }
                let step = self.performVerticalArrowStep(keyCode)
                guard step.handled else {
                    self.publishKeyboardDebug(
                        source: "repeatStoppedUnhandled",
                        keyCode: keyCode,
                        handled: false,
                        repeatCount: handledCount
                    )
                    self.stopVerticalArrowRepeat(source: "repeatStoppedUnhandled", keyCode: keyCode, publish: false)
                    completion?(handledCount)
                    return
                }

                handledCount += 1
                self.publishKeyboardDebug(
                    source: "repeatTick",
                    keyCode: keyCode,
                    handled: true,
                    repeatCount: handledCount
                )

                if step.shouldStopRepeat {
                    self.stopVerticalArrowRepeat(source: "repeatStoppedDisplayChange", keyCode: keyCode, publish: false)
                    self.publishKeyboardDebug(
                        source: "repeatStoppedDisplayChange",
                        keyCode: keyCode,
                        handled: true,
                        repeatCount: handledCount
                    )
                    completion?(handledCount)
                    return
                }

                if let maximumRepeatCount, handledCount >= maximumRepeatCount {
                    self.stopVerticalArrowRepeat(source: "repeatCompleted", keyCode: keyCode, publish: false)
                    self.publishKeyboardDebug(
                        source: "repeatCompleted",
                        keyCode: keyCode,
                        handled: true,
                        repeatCount: handledCount
                    )
                    completion?(handledCount)
                    return
                }

                let intervalNanos = Self.nanoseconds(for: interval)
                if intervalNanos > 0 {
                    try? await Task.sleep(nanoseconds: intervalNanos)
                } else {
                    await Task.yield()
                }
            }
        }
    }

    private func performVerticalArrowStep(_ keyCode: UIKeyboardHIDUsage) -> (handled: Bool, shouldStopRepeat: Bool) {
        let beforeLength = ((text ?? "") as NSString).length
        let handled = handleVerticalArrowKey?(keyCode) == true
        let afterLength = ((text ?? "") as NSString).length
        let shouldStopRepeat = handled
            && keyCode == .keyboardDownArrow
            && beforeLength != afterLength
            && (text ?? "").contains("```")
        return (handled, shouldStopRepeat)
    }

    private func stopVerticalArrowRepeat(
        source: String,
        keyCode: UIKeyboardHIDUsage,
        publish: Bool = true
    ) {
        verticalArrowRepeatTask?.cancel()
        verticalArrowRepeatTask = nil
        verticalArrowRepeatKeyCode = nil
        if publish {
            publishKeyboardDebug(source: source, keyCode: keyCode, handled: true)
        }
    }

    private static func nanoseconds(for interval: TimeInterval) -> UInt64 {
        UInt64(max(0, interval) * 1_000_000_000)
    }

    private func publishKeyboardDebug(
        source: String,
        keyCode: UIKeyboardHIDUsage,
        handled: Bool,
        repeatCount: Int = 0
    ) {
        NotificationCenter.default.post(
            name: Self.keyboardDebugNotification,
            object: self,
            userInfo: [
                "source": source,
                "key": debugName(for: keyCode),
                "handled": handled,
                "repeatCount": repeatCount,
                "selectionLocation": selectedRange.location,
                "selectionLength": selectedRange.length,
                "textLength": ((text ?? "") as NSString).length,
                "isFirstResponder": isFirstResponder
            ]
        )
    }

    private func debugName(for keyCode: UIKeyboardHIDUsage) -> String {
        switch keyCode {
        case .keyboardUpArrow:
            return "up"
        case .keyboardDownArrow:
            return "down"
        default:
            return "\(keyCode.rawValue)"
        }
    }

    public override func paste(_ sender: Any?) {
        guard isEditable else {
            super.paste(sender)
            return
        }

        let pasteboard = UIPasteboard.general
        if markdownConfiguration.core.editingMode == .source {
            if insertSourceContent(from: pasteboard) { return }
        } else if insertWYSIWYGContent(from: pasteboard) {
            return
        }

        super.paste(sender)
    }

    public override func copy(_ sender: Any?) {
        if writeSelectionToPasteboard(mode: .automatic) { return }
        super.copy(sender)
    }

    public override func cut(_ sender: Any?) {
        guard isEditable else {
            super.cut(sender)
            return
        }
        if writeSelectionToPasteboard(mode: .automatic) {
            applyPasteEdit(MarkdownTextEdit(
                range: selectedRange,
                replacement: "",
                selectedRange: NSRange(location: selectedRange.location, length: 0)
            ))
            return
        }
        super.cut(sender)
    }

    public func copyAsMarkdown(_ sender: Any?) {
        if writeSelectionToPasteboard(mode: .markdownSource) { return }
        super.copy(sender)
    }

    public func copyAsHTMLCode(_ sender: Any?) {
        if writeSelectionToPasteboard(mode: .htmlCode) { return }
        super.copy(sender)
    }

    public func copyWithoutThemeStyling(_ sender: Any?) {
        if writeSelectionToPasteboard(mode: .withoutThemeStyling) { return }
        super.copy(sender)
    }

    public func pasteAsPlainText(_ sender: Any?) {
        guard isEditable else {
            super.paste(sender)
            return
        }
        if insertPlainTextContent(from: UIPasteboard.general) { return }
        super.paste(sender)
    }

    public func pasteAsMarkdownSource(_ sender: Any?) {
        guard isEditable else {
            super.paste(sender)
            return
        }
        if insertMarkdownSourceContent(from: UIPasteboard.general) { return }
        super.paste(sender)
    }

    private func insertWYSIWYGContent(from pasteboard: UIPasteboard) -> Bool {
        if let imageEmbed = onPasteImage?(pasteboard),
           let edit = MarkdownPasteRules.blockEmbedEdit(
            embed: imageEmbed,
            in: text ?? "",
            selectedRange: selectedRange
           ) {
            applyPasteEdit(edit)
            return true
        }

        if let html = htmlString(from: pasteboard) {
            let markdown = MarkdownPasteRules.markdownText(fromHTML: html)
            if !markdown.isEmpty {
                applyPasteText(markdown)
                return true
            }
        }

        if let rtf = rtfData(from: pasteboard),
           let markdown = MarkdownPasteRules.markdownText(fromRTF: rtf),
           !markdown.isEmpty {
            applyPasteText(markdown)
            return true
        }

        if let markdown = explicitMarkdownString(from: pasteboard) {
            applyPasteText(markdown)
            return true
        }

        if let pasted = pasteboard.string {
            applyPasteText(pasted)
            return true
        }

        if let fileText = textFromPastedFileURL(pasteboard: pasteboard) {
            applyPasteText(fileText)
            return true
        }

        return false
    }

    private func insertSourceContent(from pasteboard: UIPasteboard) -> Bool {
        if let imageEmbed = onPasteImage?(pasteboard),
           let edit = MarkdownPasteRules.blockEmbedEdit(
            embed: imageEmbed,
            in: text ?? "",
            selectedRange: selectedRange
           ) {
            applyPasteEdit(edit)
            return true
        }

        if let markdown = explicitMarkdownString(from: pasteboard) {
            applyPasteText(markdown)
            return true
        }

        if let pasted = pasteboard.string {
            applyPasteText(pasted)
            return true
        }

        if let fileText = textFromPastedFileURL(pasteboard: pasteboard) {
            applyPasteText(fileText)
            return true
        }

        if let html = htmlString(from: pasteboard) {
            let markdown = MarkdownPasteRules.markdownText(fromHTML: html)
            if !markdown.isEmpty {
                applyPasteText(markdown)
                return true
            }
        }

        if let rtf = rtfData(from: pasteboard),
           let markdown = MarkdownPasteRules.markdownText(fromRTF: rtf),
           !markdown.isEmpty {
            applyPasteText(markdown)
            return true
        }

        return false
    }

    private func insertMarkdownSourceContent(from pasteboard: UIPasteboard) -> Bool {
        if let markdown = explicitMarkdownString(from: pasteboard) {
            applyPasteText(markdown)
            return true
        }

        if let pasted = pasteboard.string,
           MarkdownPasteRules.looksLikeMarkdownSource(pasted) {
            applyPasteText(pasted)
            return true
        }

        if let html = htmlString(from: pasteboard) {
            let markdown = MarkdownPasteRules.markdownText(fromHTML: html)
            if !markdown.isEmpty {
                applyPasteText(markdown)
                return true
            }
        }

        if let rtf = rtfData(from: pasteboard),
           let markdown = MarkdownPasteRules.markdownText(fromRTF: rtf),
           !markdown.isEmpty {
            applyPasteText(markdown)
            return true
        }

        if let fileText = textFromPastedFileURL(pasteboard: pasteboard) {
            applyPasteText(fileText)
            return true
        }

        if let pasted = pasteboard.string {
            applyPasteText(pasted)
            return true
        }

        return false
    }

    private func insertPlainTextContent(from pasteboard: UIPasteboard) -> Bool {
        if let pasted = pasteboard.string {
            applyPasteText(pasted)
            return true
        }

        if let rtf = rtfData(from: pasteboard),
           let text = plainText(fromRTF: rtf) {
            applyPasteText(text)
            return true
        }

        if let html = htmlString(from: pasteboard) {
            let visible = MarkdownPasteRules.visiblePlainText(
                fromMarkdown: MarkdownPasteRules.markdownText(fromHTML: html)
            )
            applyPasteText(visible)
            return true
        }

        if let fileText = textFromPastedFileURL(pasteboard: pasteboard) {
            applyPasteText(fileText)
            return true
        }

        return false
    }

    private func applyPasteText(_ text: String) {
        let sanitized = MarkdownPasteRules.sanitizedText(text)
        guard !sanitized.isEmpty else { return }
        applyPasteEdit(MarkdownTextEdit(
            range: selectedRange,
            replacement: sanitized,
            selectedRange: NSRange(location: selectedRange.location + (sanitized as NSString).length, length: 0)
        ))
    }

    private func writeSelectionToPasteboard(mode: MarkdownClipboardCopyMode) -> Bool {
        guard let markdown = selectedMarkdownSource(), !markdown.isEmpty else { return false }
        let html = MarkdownPasteRules.clipboardHTML(
            fromMarkdown: markdown,
            style: mode == .withoutThemeStyling ? .withoutThemeStyling : .semantic
        )
        var item: [String: Any] = [:]

        switch mode {
        case .markdownSource:
            item["public.utf8-plain-text"] = markdown
            item["public.plain-text"] = markdown
            for identifier in MarkdownPasteRules.markdownPasteboardTypeIdentifiers {
                item[identifier] = markdown
            }
        case .htmlCode:
            item["public.utf8-plain-text"] = html
            item["public.plain-text"] = html
            item["public.html"] = html
        case .automatic, .withoutThemeStyling:
            let visible = markdownConfiguration.core.editingMode == .source
                ? markdown
                : MarkdownPasteRules.visiblePlainText(fromMarkdown: markdown)
            item["public.utf8-plain-text"] = visible
            item["public.plain-text"] = visible
            item["public.html"] = html
            if let rtf = rtfData(fromHTML: html) {
                item["public.rtf"] = rtf
            }
            for identifier in MarkdownPasteRules.markdownPasteboardTypeIdentifiers {
                item[identifier] = markdown
            }
        }
        UIPasteboard.general.items = [item]
        return true
    }

    private func selectedVisibleText() -> String? {
        let displayText = text ?? ""
        let nsText = displayText as NSString
        guard selectedRange.location >= 0,
              selectedRange.location < nsText.length,
              selectedRange.length > 0 else {
            return nil
        }
        let safeLength = min(selectedRange.length, nsText.length - selectedRange.location)
        guard safeLength > 0 else { return nil }
        return nsText.substring(with: NSRange(location: selectedRange.location, length: safeLength))
    }

    private func selectedMarkdownSource() -> String? {
        let displayText = text ?? ""
        if let source = markdownClipboardSourceProvider?(selectedRange, displayText), !source.isEmpty {
            return source
        }
        let nsText = displayText as NSString
        guard selectedRange.location >= 0,
              selectedRange.location < nsText.length,
              selectedRange.length > 0 else {
            return nil
        }
        let safeLength = min(selectedRange.length, nsText.length - selectedRange.location)
        guard safeLength > 0 else { return nil }
        return nsText.substring(with: NSRange(location: selectedRange.location, length: safeLength))
    }

    private func explicitMarkdownString(from pasteboard: UIPasteboard) -> String? {
        string(from: pasteboard, typeIdentifiers: MarkdownPasteRules.markdownPasteboardTypeIdentifiers)
    }

    private func htmlString(from pasteboard: UIPasteboard) -> String? {
        string(from: pasteboard, typeIdentifiers: ["public.html"])
    }

    private func rtfData(from pasteboard: UIPasteboard) -> Data? {
        for identifier in ["public.rtf"] {
            if let data = pasteboard.data(forPasteboardType: identifier), !data.isEmpty {
                return data
            }
            for item in pasteboard.items {
                if let data = item[identifier] as? Data, !data.isEmpty {
                    return data
                }
            }
        }
        return nil
    }

    private func string(from pasteboard: UIPasteboard, typeIdentifiers: [String]) -> String? {
        for identifier in typeIdentifiers {
            if let value = pasteboard.value(forPasteboardType: identifier) as? String, !value.isEmpty {
                return value
            }
            if let value = pasteboard.value(forPasteboardType: identifier) as? NSString, value.length > 0 {
                return value as String
            }
            if let data = pasteboard.data(forPasteboardType: identifier), !data.isEmpty {
                if let value = String(data: data, encoding: .utf8), !value.isEmpty {
                    return value
                }
                if let value = String(data: data, encoding: .utf16), !value.isEmpty {
                    return value
                }
            }
        }

        for item in pasteboard.items {
            for identifier in typeIdentifiers {
                if let value = item[identifier] as? String, !value.isEmpty {
                    return value
                }
                if let value = item[identifier] as? NSString, value.length > 0 {
                    return value as String
                }
                if let data = item[identifier] as? Data, !data.isEmpty {
                    if let value = String(data: data, encoding: .utf8), !value.isEmpty {
                        return value
                    }
                    if let value = String(data: data, encoding: .utf16), !value.isEmpty {
                        return value
                    }
                }
            }
        }
        return nil
    }

    private func applyPasteEdit(_ edit: MarkdownTextEdit) {
        if applyCorePasteEdit?(edit) == true {
            return
        }
        _ = delegate?.textView?(
            self,
            shouldChangeTextIn: edit.range,
            replacementText: edit.replacement
        )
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

    private func textFromPastedFileURL(pasteboard: UIPasteboard) -> String? {
        var candidates: [URL] = []
        if let url = pasteboard.url {
            candidates.append(url)
        }
        candidates.append(contentsOf: pasteboard.urls ?? [])

        for url in candidates where url.isFileURL {
            guard MarkdownPasteRules.pastableTextExtensions.contains(url.pathExtension.lowercased()) else { continue }
            if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
            if let text = try? String(contentsOf: url) { return text }
        }
        return nil
    }

    public func restyleMarkdown(
        activeTokenIndices: Set<Int> = [],
        wikiLinkIDProvider: @escaping (NSRange) -> String? = { _ in nil },
        displayState: MarkdownDisplayState? = nil,
        parsedDocument: MarkdownParsedDocument? = nil,
        sourceScopedRanges: [NSRange]? = nil,
        renderInvalidation: EditorRenderInvalidation = .full
    ) {
        isRestylingMarkdown = true
        defer { isRestylingMarkdown = false }

        let text = displayState?.display ?? self.text ?? ""
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let codeFontSize = round(baseMarkdownFont.pointSize * markdownConfiguration.core.codeBlock.fontSizeScale)
        let codeFont = UIFont.monospacedSystemFont(ofSize: codeFontSize, weight: .regular)
        let baseParagraph = NSMutableParagraphStyle()
        let baseLineHeight = markdownConfiguration.core.paragraph.resolvedLineHeight(
            baseLineHeight: ceil(baseMarkdownFont.lineHeight)
        )
        baseParagraph.minimumLineHeight = baseLineHeight
        baseParagraph.maximumLineHeight = baseLineHeight
        baseParagraph.paragraphSpacing = ceil(baseMarkdownFont.lineHeight * markdownConfiguration.core.paragraph.spacingFactor)
        baseParagraph.alignment = markdownConfiguration.core.paragraph.alignment.uiKitTextAlignment

        let attributed = NSMutableAttributedString(string: text, attributes: [
            .font: baseMarkdownFont,
            .foregroundColor: markdownConfiguration.theme.bodyText,
            .paragraphStyle: baseParagraph
        ])

        let sourceText = displayState?.storage ?? text
        let document = MarkdownDocumentQuery.document(
            text: sourceText,
            document: parsedDocument,
            configuration: markdownConfiguration.core
        )
        let renderPlan: EditorRenderPlan
        if let displayState {
            renderPlan = EditorRenderPipeline.makePlan(
                displayState: displayState,
                activeTokenIndices: activeTokenIndices,
                document: document,
                scopedStorageRanges: sourceScopedRanges,
                invalidation: renderInvalidation,
                configuration: markdownConfiguration.core,
                wikiLinkResolver: markdownConfiguration.services.wikiLinks,
                wikiLinkIDProvider: wikiLinkIDProvider,
                syntaxHighlighter: markdownConfiguration.services.syntaxHighlighter
            )
        } else {
            renderPlan = EditorRenderPipeline.makePlan(
                text: text,
                activeTokenIndices: activeTokenIndices,
                document: document,
                scopedStorageRanges: sourceScopedRanges,
                invalidation: renderInvalidation,
                configuration: markdownConfiguration.core,
                wikiLinkResolver: markdownConfiguration.services.wikiLinks,
                wikiLinkIDProvider: wikiLinkIDProvider,
                syntaxHighlighter: markdownConfiguration.services.syntaxHighlighter
            )
        }
        MarkdownStyleApplierUIKit.apply(
            plans: renderPlan.styledRanges,
            to: attributed,
            baseFont: baseMarkdownFont,
            codeFont: codeFont,
            configuration: markdownConfiguration,
            tableLayoutWidth: textContainer.size.width
        )

        let selectedRange = self.selectedRange
        UIKitRenderAdapter.apply(
            attributed: attributed,
            renderPlan: renderPlan,
            to: textStorage,
            fullRange: fullRange
        )
        let safeSelection: NSRange
        if selectedRange.location <= fullRange.length,
           selectedRange.location + selectedRange.length <= fullRange.length {
            safeSelection = selectedRange
        } else {
            safeSelection = NSRange(location: min(selectedRange.location, fullRange.length), length: 0)
        }
        self.selectedRange = safeSelection
        typingAttributes = [
            .font: baseMarkdownFont,
            .foregroundColor: markdownConfiguration.theme.bodyText,
            .paragraphStyle: baseParagraph
        ]
        setNeedsDisplay()
    }

    private func drawBlockQuoteBars(in rect: CGRect) {
        guard textStorage.length > 0 else { return }

        guard let characterRange = markdownLayoutBridge.visibleCharacterRange(in: rect),
              characterRange.length > 0 else { return }

        for run in blockQuoteBarRuns(in: characterRange) {
            let visibleCharacterRange = NSIntersectionRange(characterRange, run.range)
            guard visibleCharacterRange.length > 0 else { continue }
            drawBlockQuoteBar(
                depth: run.depth,
                characterRange: visibleCharacterRange,
                dirtyRect: rect
            )
        }
    }

    private func blockQuoteBarRuns(in characterRange: NSRange) -> [MarkdownBlockQuoteBarRun] {
        var runs: [MarkdownBlockQuoteRun] = []
        textStorage.enumerateAttribute(.blockQuoteLevel, in: characterRange, options: []) { value, attrRange, _ in
            guard let level = blockQuoteLevel(from: value), level > 0 else { return }
            let intersection = NSIntersectionRange(characterRange, attrRange)
            guard intersection.length > 0 else { return }
            runs.append(MarkdownBlockQuoteRun(range: intersection, level: level))
        }
        return MarkdownBlockQuoteRunMerging.visualBarRuns(from: runs, in: textStorage.string)
    }

    private func blockQuoteLevel(from value: Any?) -> Int? {
        if let intValue = value as? Int {
            return intValue
        }
        if let numberValue = value as? NSNumber {
            return numberValue.intValue
        }
        return nil
    }

    private func drawBlockQuoteBar(depth: Int, characterRange: NSRange, dirtyRect: CGRect) {
        let lineFragments = markdownLayoutBridge.lineFragments(for: characterRange)
        guard !lineFragments.isEmpty else { return }

        let color = (textStorage.attribute(.blockQuoteBarColor, at: characterRange.location, effectiveRange: nil) as? UIColor)
            ?? markdownConfiguration.theme.mutedText
        let backgroundColor = (textStorage.attribute(.blockQuoteBackgroundColor, at: characterRange.location, effectiveRange: nil) as? UIColor)
            ?? markdownConfiguration.theme.blockQuoteBackground
        let indentPerLevel = markdownConfiguration.core.blockQuote.indentPerLevel
        let barWidth = max(2, min(4, floor(indentPerLevel * 0.16)))
        let horizontalInset = max(4, floor((indentPerLevel - barWidth) * 0.25))
        let scale = window?.screen.scale ?? UIScreen.main.scale

        func snap(_ value: CGFloat) -> CGFloat {
            (value * scale).rounded(.toNearestOrAwayFromZero) / scale
        }

        let originX = textContainerInset.left + textContainer.lineFragmentPadding
        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        for fragment in lineFragments {
            let usedRect = fragment.usedRect
            let y = floor(usedRect.minY * scale) / scale
            let lineMaxY = ceil(usedRect.maxY * scale) / scale
            guard lineMaxY > y else { continue }
            minY = min(minY, y)
            maxY = max(maxY, lineMaxY)
        }

        guard minY.isFinite, maxY.isFinite, maxY > minY else { return }

        if backgroundColor.cgColor.alpha > 0 {
            let backgroundRect = CGRect(
                x: textContainerInset.left,
                y: minY,
                width: textContainer.size.width,
                height: maxY - minY
            )
            if backgroundRect.intersects(dirtyRect.insetBy(dx: -8, dy: -4)) {
                backgroundColor.setFill()
                UIBezierPath(rect: backgroundRect).fill()
            }
        }

        let x = snap(originX + horizontalInset + (CGFloat(max(depth, 1) - 1) * indentPerLevel))
        let barRect = CGRect(
            x: x,
            y: minY,
            width: snap(barWidth),
            height: maxY - minY
        )
        guard barRect.intersects(dirtyRect.insetBy(dx: -8, dy: -4)) else { return }

        color.withAlphaComponent(0.65).setFill()
        UIBezierPath(
            roundedRect: barRect,
            cornerRadius: barWidth / 2
        ).fill()
    }

    private func drawTableBackgrounds(in rect: CGRect) {
        drawTableRows(in: rect, drawsBackgrounds: true)
    }

    private func drawTableBorders(in rect: CGRect) {
        drawTableRows(in: rect, drawsBackgrounds: false)
    }

    private func drawTableRows(in dirtyRect: CGRect, drawsBackgrounds: Bool) {
        guard textStorage.length > 0 else { return }

        guard let visibleCharacterRange = markdownLayoutBridge.visibleCharacterRange(in: dirtyRect),
              visibleCharacterRange.length > 0 else { return }

        var drawnLineStarts = Set<Int>()
        textStorage.enumerateAttribute(.markdownTable, in: visibleCharacterRange, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            let tableRange = NSIntersectionRange(visibleCharacterRange, attrRange)
            guard tableRange.length > 0 else { return }

            for fragment in self.markdownLayoutBridge.lineFragments(for: tableRange) {
                let lineCharacterRange = fragment.characterRange
                guard lineCharacterRange.length > 0,
                      !drawnLineStarts.contains(lineCharacterRange.location) else {
                    continue
                }
                drawnLineStarts.insert(lineCharacterRange.location)

                let rowRect = self.tableRowRect(forUsedRect: fragment.usedRect)
                guard rowRect.width > 1, rowRect.height > 1,
                      rowRect.intersects(dirtyRect.insetBy(dx: -8, dy: -4)) else {
                    continue
                }
                let borderColor = self.tableBorderColor(at: lineCharacterRange.location)

                if drawsBackgrounds {
                    if self.tableRangeContainsHeader(lineCharacterRange) {
                        self.tableHeaderBackgroundColor(at: lineCharacterRange.location).setFill()
                        UIBezierPath(rect: rowRect).fill()
                    } else if let row = self.tableRowIndex(in: lineCharacterRange), row.isMultiple(of: 2) == false {
                        self.tableAlternateRowBackgroundColor(at: lineCharacterRange.location).setFill()
                        UIBezierPath(rect: rowRect).fill()
                    }
                } else {
                    borderColor.setStroke()
                    let path = UIBezierPath(rect: rowRect)
                    path.lineWidth = self.tableStrokeWidth()
                    path.stroke()

                    for x in self.tableSeparatorXPositions(in: lineCharacterRange, rowRect: rowRect) {
                        let separator = UIBezierPath()
                        separator.move(to: CGPoint(x: x, y: rowRect.minY))
                        separator.addLine(to: CGPoint(x: x, y: rowRect.maxY))
                        separator.lineWidth = self.tableStrokeWidth()
                        separator.stroke()
                    }
                }
            }
        }
    }

    private func tableRowRect(forUsedRect usedRect: CGRect) -> CGRect {
        let x = max(textContainerInset.left + textContainer.lineFragmentPadding - 6, usedRect.minX - 6)
        let containerRight = textContainerInset.left + textContainer.size.width
        return CGRect(
            x: x,
            y: usedRect.minY + 1,
            width: max(containerRight - x, usedRect.width + 12, 72),
            height: max(usedRect.height - 2, 12)
        ).integral
    }

    private func tableSeparatorXPositions(in characterRange: NSRange, rowRect: CGRect) -> [CGFloat] {
        let nsString = textStorage.string as NSString
        guard NSMaxRange(characterRange) <= nsString.length else { return [] }
        var positions: [CGFloat] = []
        var tabOrdinal = 0
        let tabInterval = tableTabInterval(at: characterRange.location)

        for offset in 0..<characterRange.length {
            let location = characterRange.location + offset
            guard nsString.character(at: location) == 9 else { continue }

            if tabOrdinal > 0 {
                positions.append(rowRect.minX + CGFloat(tabOrdinal) * tabInterval)
            }
            tabOrdinal += 1
        }

        return positions
    }

    private func tableTabInterval(at location: Int) -> CGFloat {
        if let paragraphStyle = textStorage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle,
           paragraphStyle.defaultTabInterval > 0 {
            return paragraphStyle.defaultTabInterval
        }
        if let font = textStorage.attribute(.font, at: location, effectiveRange: nil) as? UIFont {
            return max(128, ceil(font.pointSize * 10))
        }
        return 128
    }

    private func tableRangeContainsHeader(_ range: NSRange) -> Bool {
        var found = false
        textStorage.enumerateAttribute(.markdownTableHeader, in: range, options: []) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    private func tableBorderColor(at location: Int) -> UIColor {
        (textStorage.attribute(.markdownTableBorderColor, at: location, effectiveRange: nil) as? UIColor)
            ?? markdownConfiguration.theme.tableBorder
    }

    private func tableHeaderBackgroundColor(at location: Int) -> UIColor {
        (textStorage.attribute(.markdownTableHeaderBackgroundColor, at: location, effectiveRange: nil) as? UIColor)
            ?? markdownConfiguration.theme.tableHeaderBackground
    }

    private func tableAlternateRowBackgroundColor(at location: Int) -> UIColor {
        (textStorage.attribute(.markdownTableAlternateRowBackgroundColor, at: location, effectiveRange: nil) as? UIColor)
            ?? markdownConfiguration.theme.tableAlternateRowBackground
    }

    private func tableRowIndex(in range: NSRange) -> Int? {
        var rowIndex: Int?
        textStorage.enumerateAttribute(.markdownTableRowIndex, in: range, options: []) { value, _, stop in
            if let value = value as? Int {
                rowIndex = value
                stop.pointee = true
            } else if let value = value as? NSNumber {
                rowIndex = value.intValue
                stop.pointee = true
            }
        }
        return rowIndex
    }

    private func tableStrokeWidth() -> CGFloat {
        let scale = window?.screen.scale ?? UIScreen.main.scale
        return max(1.0 / scale, 0.5)
    }

    private func drawSourcePreviewContainers(in rect: CGRect, pass: SourcePreviewContainerDrawPass) {
        guard textStorage.length > 0 else { return }

        guard let characterRange = markdownLayoutBridge.visibleCharacterRange(in: rect),
              characterRange.length > 0 else { return }

        var drawnRanges = Set<String>()
        textStorage.enumerateAttribute(.markdownSourcePreviewContainer, in: characterRange, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            let visibleRange = NSIntersectionRange(characterRange, attrRange)
            guard visibleRange.length > 0 else { return }
            var effectiveRange = NSRange(location: NSNotFound, length: 0)
            _ = textStorage.attribute(
                .markdownSourcePreviewContainer,
                at: visibleRange.location,
                longestEffectiveRange: &effectiveRange,
                in: NSRange(location: 0, length: textStorage.length)
            )
            let containerRange = effectiveRange.location != NSNotFound ? effectiveRange : attrRange
            let key = "\(containerRange.location):\(containerRange.length)"
            guard drawnRanges.insert(key).inserted else { return }
            drawSourcePreviewContainer(characterRange: containerRange, dirtyRect: rect, pass: pass)
        }
    }

    private func drawSourcePreviewContainer(
        characterRange containerRange: NSRange,
        dirtyRect: CGRect,
        pass: SourcePreviewContainerDrawPass
    ) {
        let nsText = textStorage.string as NSString
        guard containerRange.location >= 0,
              NSMaxRange(containerRange) <= nsText.length,
              let labelRange = sourcePreviewLabelRange(in: containerRange) else {
            return
        }
        let label = nsText.substring(with: labelRange)
        guard !label.isEmpty else { return }

        let font = UIFont.monospacedSystemFont(
            ofSize: max(10, baseMarkdownFont.pointSize * 0.82),
            weight: .medium
        )
        let textColor = markdownConfiguration.theme.mutedText
        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor
        ]
        let textSize = (label as NSString).size(withAttributes: textAttributes)
        let horizontalPadding: CGFloat = 18
        let verticalPadding: CGFloat = 7
        let tabWidth = ceil(max(128, textSize.width + horizontalPadding * 2))
        let tabHeight = ceil(max(30, textSize.height + verticalPadding * 2))

        let contentRect = markdownLayoutBridge.contentRect(for: labelRange)
        let fallbackRect = markdownLayoutBridge.lineFragments(for: labelRange).first?.usedRect
        guard let anchorRect = contentRect ?? fallbackRect else { return }

        let scale = window?.screen.scale ?? UIScreen.main.scale
        let strokeWidth = max(1.0 / scale, 0.5)
        func align(_ value: CGFloat) -> CGFloat {
            (value * scale).rounded(.toNearestOrAwayFromZero) / scale
        }

        let tabRect = CGRect(
            x: align(anchorRect.minX - horizontalPadding),
            y: align(anchorRect.midY - tabHeight / 2),
            width: tabWidth,
            height: tabHeight
        )
        guard !tabRect.isEmpty, !tabRect.isNull else { return }

        let visualRange = sourcePreviewVisualRange(containerRange: containerRange, labelRange: labelRange)
        let contentRects = sourcePreviewContentRects(for: visualRange)
        let maxContentY = contentRects.map(\.maxY).max() ?? tabRect.maxY
        let maxContentX = contentRects.map(\.maxX).max() ?? tabRect.maxX
        let containerRight = textContainerInset.left + textContainer.size.width - strokeWidth
        let bodyTop = align(tabRect.maxY - strokeWidth)
        let bodyRight = align(max(containerRight, maxContentX + horizontalPadding, tabRect.maxX + 96))
        let bodyBottom = align(max(maxContentY + 10, bodyTop + 48))
        let bodyRect = CGRect(
            x: tabRect.minX,
            y: bodyTop,
            width: max(1, bodyRight - tabRect.minX),
            height: max(1, bodyBottom - bodyTop)
        )
        let expandedDirtyRect = dirtyRect.insetBy(dx: -12, dy: -12)
        guard tabRect.union(bodyRect).intersects(expandedDirtyRect) else { return }

        markdownConfiguration.theme.codeBlockBackground.setFill()
        textColor.withAlphaComponent(0.42).setStroke()
        let path = sourcePreviewContainerPath(
            tabRect: tabRect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2),
            bodyRect: bodyRect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2),
            radius: 9
        )
        path.lineWidth = strokeWidth
        switch pass {
        case .fill:
            path.fill()
        case .stroke:
            path.stroke()
            drawSourcePreviewLabel(
                label,
                in: tabRect,
                textSize: textSize,
                attributes: textAttributes
            )
        }
    }

    private func drawSourcePreviewLabel(
        _ label: String,
        in tabRect: CGRect,
        textSize: CGSize,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let textRect = CGRect(
            x: tabRect.midX - textSize.width / 2,
            y: tabRect.midY - textSize.height / 2,
            width: textSize.width + 1,
            height: textSize.height + 1
        )
        (label as NSString).draw(in: textRect, withAttributes: attributes)
    }

    private func sourcePreviewLabelRange(in containerRange: NSRange) -> NSRange? {
        guard containerRange.location >= 0,
              NSMaxRange(containerRange) <= textStorage.length else {
            return nil
        }

        var result: NSRange?
        textStorage.enumerateAttribute(.markdownSourcePreviewLabel, in: containerRange, options: []) { value, attrRange, stop in
            guard value != nil else { return }
            result = attrRange
            stop.pointee = true
        }
        return result
    }

    private func sourcePreviewVisualRange(containerRange: NSRange, labelRange: NSRange) -> NSRange {
        let nsText = textStorage.string as NSString
        var lowerBound = labelRange.location
        var upperBound = NSMaxRange(containerRange)
        let newline = unichar(10)

        while lowerBound < upperBound,
              nsText.character(at: lowerBound) == newline {
            lowerBound += 1
        }
        while upperBound > lowerBound,
              nsText.character(at: upperBound - 1) == newline {
            upperBound -= 1
        }

        if upperBound <= lowerBound {
            return labelRange
        }
        return NSRange(location: lowerBound, length: upperBound - lowerBound)
    }

    private func sourcePreviewContentRects(for range: NSRange) -> [CGRect] {
        var rects = markdownLayoutBridge.lineFragments(for: range).map(\.usedRect)
        rects.append(contentsOf: sourcePreviewAttachmentRects(for: range))
        return rects
    }

    private func sourcePreviewAttachmentRects(for range: NSRange) -> [CGRect] {
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let validRange = NSIntersectionRange(fullRange, range)
        guard validRange.length > 0 else { return [] }

        var rects: [CGRect] = []
        textStorage.enumerateAttribute(.attachment, in: validRange, options: []) { [weak self] value, attrRange, _ in
            guard let self,
                  let attachment = value as? NSTextAttachment,
                  let lineRect = markdownLayoutBridge.lineFragments(for: attrRange).first?.usedRect else {
                return
            }
            let bounds = attachment.bounds
            guard bounds.width > 0, bounds.height > 0 else { return }
            rects.append(CGRect(
                x: lineRect.minX + bounds.minX,
                y: lineRect.minY,
                width: bounds.width,
                height: bounds.height
            ))
        }
        return rects
    }

    private func sourcePreviewContainerPath(tabRect rawTabRect: CGRect, bodyRect rawBodyRect: CGRect, radius: CGFloat) -> UIBezierPath {
        let tabRect = rawTabRect.standardized
        let bodyRect = rawBodyRect.standardized
        let tabRadius = min(radius, tabRect.width / 2, tabRect.height / 2)
        let bodyRadius = min(radius, bodyRect.width / 2, bodyRect.height / 2)
        let path = UIBezierPath()

        path.move(to: CGPoint(x: tabRect.minX + tabRadius, y: tabRect.minY))
        path.addLine(to: CGPoint(x: tabRect.maxX - tabRadius, y: tabRect.minY))
        path.addCurve(
            to: CGPoint(x: tabRect.maxX, y: tabRect.minY + tabRadius),
            controlPoint1: CGPoint(x: tabRect.maxX - tabRadius * 0.45, y: tabRect.minY),
            controlPoint2: CGPoint(x: tabRect.maxX, y: tabRect.minY + tabRadius * 0.45)
        )
        path.addLine(to: CGPoint(x: tabRect.maxX, y: bodyRect.minY))
        path.addLine(to: CGPoint(x: bodyRect.maxX - bodyRadius, y: bodyRect.minY))
        path.addCurve(
            to: CGPoint(x: bodyRect.maxX, y: bodyRect.minY + bodyRadius),
            controlPoint1: CGPoint(x: bodyRect.maxX - bodyRadius * 0.45, y: bodyRect.minY),
            controlPoint2: CGPoint(x: bodyRect.maxX, y: bodyRect.minY + bodyRadius * 0.45)
        )
        path.addLine(to: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY - bodyRadius))
        path.addCurve(
            to: CGPoint(x: bodyRect.maxX - bodyRadius, y: bodyRect.maxY),
            controlPoint1: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY - bodyRadius * 0.45),
            controlPoint2: CGPoint(x: bodyRect.maxX - bodyRadius * 0.45, y: bodyRect.maxY)
        )
        path.addLine(to: CGPoint(x: bodyRect.minX + bodyRadius, y: bodyRect.maxY))
        path.addCurve(
            to: CGPoint(x: bodyRect.minX, y: bodyRect.maxY - bodyRadius),
            controlPoint1: CGPoint(x: bodyRect.minX + bodyRadius * 0.45, y: bodyRect.maxY),
            controlPoint2: CGPoint(x: bodyRect.minX, y: bodyRect.maxY - bodyRadius * 0.45)
        )
        path.addLine(to: CGPoint(x: bodyRect.minX, y: tabRect.minY + tabRadius))
        path.addCurve(
            to: CGPoint(x: tabRect.minX + tabRadius, y: tabRect.minY),
            controlPoint1: CGPoint(x: tabRect.minX, y: tabRect.minY + tabRadius * 0.45),
            controlPoint2: CGPoint(x: tabRect.minX + tabRadius * 0.45, y: tabRect.minY)
        )
        path.close()
        return path
    }

    private func drawCodeBlockBackgrounds(in rect: CGRect) {
        guard textStorage.length > 0 else { return }

        guard let characterRange = markdownLayoutBridge.visibleCharacterRange(in: rect),
              characterRange.length > 0 else { return }

        let continuousBackground = markdownConfiguration.core.codeBlock.continuousBackground
        var drawnLineStarts = Set<Int>()
        textStorage.enumerateAttribute(.markdownCodeBlock, in: characterRange, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            let visibleCharacterRange = NSIntersectionRange(characterRange, attrRange)
            guard visibleCharacterRange.length > 0 else { return }
            let color = (textStorage.attribute(.backgroundColor, at: visibleCharacterRange.location, effectiveRange: nil) as? UIColor)
                ?? markdownConfiguration.theme.codeBlockBackground
            var continuousRows: [CGRect] = []

            for fragment in self.markdownLayoutBridge.lineFragments(for: visibleCharacterRange) {
                guard !drawnLineStarts.contains(fragment.characterRange.location) else {
                    continue
                }
                drawnLineStarts.insert(fragment.characterRange.location)
                let rowRect = CGRect(
                    x: self.textContainerInset.left,
                    y: fragment.usedRect.minY,
                    width: self.textContainer.size.width,
                    height: max(fragment.usedRect.height, ceil(self.baseMarkdownFont.lineHeight))
                ).integral
                guard rowRect.intersects(rect.insetBy(dx: -8, dy: -4)) else { continue }
                if continuousBackground {
                    continuousRows.append(rowRect)
                    continue
                }
                color.setFill()
                UIBezierPath(rect: rowRect).fill()
            }

            if continuousBackground,
               let firstRow = continuousRows.min(by: { $0.minY < $1.minY }),
               let lastRow = continuousRows.max(by: { $0.maxY < $1.maxY }) {
                let blockRect = CGRect(
                    x: firstRow.minX,
                    y: firstRow.minY,
                    width: firstRow.width,
                    height: lastRow.maxY - firstRow.minY
                ).integral
                guard blockRect.intersects(rect.insetBy(dx: -8, dy: -4)) else { return }
                color.setFill()
                UIBezierPath(rect: blockRect).fill()
            }
        }
    }

    private func drawHorizontalRules(in rect: CGRect) {
        guard textStorage.length > 0 else { return }

        guard let characterRange = markdownLayoutBridge.visibleCharacterRange(in: rect),
              characterRange.length > 0 else { return }

        textStorage.enumerateAttribute(.horizontalRule, in: characterRange, options: []) { [weak self] value, attrRange, _ in
            guard let self, value != nil else { return }
            let visibleCharacterRange = NSIntersectionRange(characterRange, attrRange)
            guard visibleCharacterRange.length > 0 else { return }
            drawHorizontalRule(characterRange: visibleCharacterRange, dirtyRect: rect)
        }
    }

    private func drawHorizontalRule(characterRange: NSRange, dirtyRect: CGRect) {
        let lineFragments = markdownLayoutBridge.lineFragments(for: characterRange)
        guard !lineFragments.isEmpty else { return }

        let color = (textStorage.attribute(.horizontalRuleColor, at: characterRange.location, effectiveRange: nil) as? UIColor)
            ?? markdownConfiguration.theme.mutedText
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let lineHeight = max(1.0 / scale, 1.0)
        let x = textContainerInset.left + textContainer.lineFragmentPadding
        let width = max(0, bounds.width - textContainerInset.left - textContainerInset.right - (textContainer.lineFragmentPadding * 2))
        guard width > 0 else { return }

        color.withAlphaComponent(0.65).setFill()
        for fragment in lineFragments {
            let y = ((fragment.usedRect.midY - (lineHeight / 2)) * scale)
                .rounded(.toNearestOrAwayFromZero) / scale
            let lineRect = CGRect(x: x, y: y, width: width, height: lineHeight)
            guard lineRect.intersects(dirtyRect.insetBy(dx: -8, dy: -4)) else { continue }
            UIBezierPath(roundedRect: lineRect, cornerRadius: lineHeight / 2).fill()
        }
    }

    func scheduleRevealSelectionInVisibleRect(
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) {
        scheduledRevealGeneration += 1
        let generation = scheduledRevealGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self, self.scheduledRevealGeneration == generation else { return }
            self.revealSelectionInVisibleRect(policy: policy, reason: reason)
        }
    }

    func scheduleMinimalRevealSelectionInVisibleRect(reason: String) {
        scheduleRevealSelectionInVisibleRect(
            policy: markdownConfiguration.core.caretReveal.minimalPolicy,
            reason: reason
        )
    }

    func scheduleJumpRevealSelectionInVisibleRect(reason: String) {
        scheduleRevealSelectionInVisibleRect(
            policy: markdownConfiguration.core.caretReveal.centerIfFarAwayPolicy,
            reason: reason
        )
    }

    func scheduleCenterSelectionInVisibleRect(reason: String) {
        scheduleRevealSelectionInVisibleRect(policy: .center, reason: reason)
    }

    @discardableResult
    func revealSelectionInVisibleRect(
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) -> Bool {
        revealCharacterRangeInVisibleRect(selectedRange, policy: policy, reason: reason)
    }

    @discardableResult
    func centerSelectionInVisibleRect(reason: String) -> Bool {
        revealSelectionInVisibleRect(policy: .center, reason: reason)
    }

    @discardableResult
    func revealCharacterRangeInVisibleRect(
        _ range: NSRange,
        policy: MarkdownCaretRevealPolicy,
        reason: String
    ) -> Bool {
        guard centersSelectionAfterEdit,
              bounds.height > 0,
              textContainer.size.height > 0 else {
            markdownEditorUIKitLogger.debug("Caret reveal skipped. reason=\(reason, privacy: .public)")
            return false
        }

        updateCaretCenteringBottomInset()
        layoutIfNeeded()

        let documentLength = ((text ?? "") as NSString).length
        let selection = CaretRevealPlanner.clampedRange(range, documentLength: documentLength)
        let queryRange = CaretRevealPlanner.queryRange(for: selection, documentLength: documentLength)
        markdownLayoutBridge.ensureLayout(for: queryRange)

        var caretRect = CGRect(
            x: textContainerInset.left,
            y: textContainerInset.top,
            width: 1,
            height: baseMarkdownFont.lineHeight
        )
        if let rect = markdownLayoutBridge.contentRect(for: queryRange),
           rect.origin.x.isFinite,
           rect.origin.y.isFinite,
           rect.width.isFinite,
           rect.height.isFinite {
            caretRect = rect
        }
        if caretRect.height <= 0 || !caretRect.height.isFinite {
            caretRect.size.height = baseMarkdownFont.lineHeight
        }

        let viewport = caretVisibleViewport()
        let currentVisibleTopY = viewport.visibleTopY
        guard let targetY = CaretRevealPlanner.targetY(
            for: policy,
            caretRect: caretRect,
            currentY: currentVisibleTopY,
            visibleHeight: viewport.visibleHeight,
            lineHeight: baseMarkdownFont.lineHeight,
            configuration: markdownConfiguration.core.caretReveal
        ) else {
            publishCaretCenteringDebug(
                reason: reason,
                policy: policy,
                selection: selection,
                caretMidY: caretRect.midY,
                scrollY: currentVisibleTopY,
                visibleHeight: viewport.visibleHeight
            )
            if reason != "selectionDidChange" {
                markdownEditorUIKitLogger.debug(
                    "Caret reveal already satisfied. reason=\(reason, privacy: .public), policy=\(CaretRevealPlanner.debugName(for: policy), privacy: .public), caretMidY=\(caretRect.midY, privacy: .public), visibleY=\(currentVisibleTopY, privacy: .public), visibleHeight=\(viewport.visibleHeight, privacy: .public)"
                )
            }
            return false
        }

        let clampedContentOffsetY = min(
            max(targetY - viewport.adjustedTopInset, viewport.minContentOffsetY),
            viewport.maxContentOffsetY
        )
        guard abs(clampedContentOffsetY - contentOffset.y) > 0.5 else {
            publishCaretCenteringDebug(
                reason: reason,
                policy: policy,
                selection: selection,
                caretMidY: caretRect.midY,
                scrollY: currentVisibleTopY,
                visibleHeight: viewport.visibleHeight
            )
            if reason != "selectionDidChange" {
                markdownEditorUIKitLogger.debug(
                    "Caret reveal target already reached. reason=\(reason, privacy: .public), policy=\(CaretRevealPlanner.debugName(for: policy), privacy: .public), caretMidY=\(caretRect.midY, privacy: .public), visibleY=\(currentVisibleTopY, privacy: .public), visibleHeight=\(viewport.visibleHeight, privacy: .public)"
                )
            }
            return false
        }

        let previousContentOffsetY = contentOffset.y
        setContentOffset(CGPoint(x: contentOffset.x, y: clampedContentOffsetY), animated: false)
        publishCaretCenteringDebug(
            reason: reason,
            policy: policy,
            selection: selection,
            caretMidY: caretRect.midY,
            scrollY: contentOffset.y + viewport.adjustedTopInset,
            visibleHeight: viewport.visibleHeight
        )
        markdownEditorUIKitLogger.debug(
            "Caret revealed. reason=\(reason, privacy: .public), policy=\(CaretRevealPlanner.debugName(for: policy), privacy: .public), selection=(\(selection.location, privacy: .public), \(selection.length, privacy: .public)), caretMidY=\(caretRect.midY, privacy: .public), fromY=\(previousContentOffsetY, privacy: .public), targetY=\(clampedContentOffsetY, privacy: .public), finalY=\(self.contentOffset.y, privacy: .public), visibleHeight=\(viewport.visibleHeight, privacy: .public), keyboardInset=\(self.managedKeyboardAvoidanceBottomInset, privacy: .public)"
        )
        return true
    }

    private func updateCaretCenteringBottomInset() {
        let desiredManagedInset = centersSelectionAfterEdit && bounds.height > 0 ? bounds.height / 2 : 0
        guard abs(desiredManagedInset - managedCaretCenteringBottomInset) > 0.5 else { return }

        let baseBottomInset = max(
            0,
            contentInset.bottom - managedCaretCenteringBottomInset - managedKeyboardAvoidanceBottomInset
        )
        managedCaretCenteringBottomInset = desiredManagedInset
        contentInset.bottom = baseBottomInset + managedCaretCenteringBottomInset + managedKeyboardAvoidanceBottomInset
        scrollIndicatorInsets.bottom = contentInset.bottom
        invalidateRenderedMarkdownIfViewportChanged(reason: "caretInsetChanged", force: true)
    }

    private func invalidateRenderedMarkdownIfViewportChanged(reason: String, force: Bool = false) {
        guard force || !bounds.equalTo(lastDrawingInvalidationBounds) else { return }
        lastDrawingInvalidationBounds = bounds
        drawingInvalidationGeneration += 1
        setNeedsDisplay()
        onRenderedViewportChange?(reason)
    }

    private struct CaretVisibleViewport {
        var adjustedTopInset: CGFloat
        var visibleTopY: CGFloat
        var visibleHeight: CGFloat
        var minContentOffsetY: CGFloat
        var maxContentOffsetY: CGFloat
    }

    private func caretVisibleViewport() -> CaretVisibleViewport {
        let viewport = MarkdownViewportLayoutCoordinator.caretVisibleViewport(
            from: MarkdownViewportLayoutSnapshot(
                bounds: bounds,
                contentSize: contentSize,
                contentOffset: contentOffset,
                adjustedContentInset: MarkdownViewportInsets(
                    top: adjustedContentInset.top,
                    left: adjustedContentInset.left,
                    bottom: adjustedContentInset.bottom,
                    right: adjustedContentInset.right
                ),
                managedCaretBottomInset: managedCaretCenteringBottomInset,
                managedKeyboardBottomInset: managedKeyboardAvoidanceBottomInset,
                lineHeight: baseMarkdownFont.lineHeight
            )
        )
        return CaretVisibleViewport(
            adjustedTopInset: viewport.adjustedTopInset,
            visibleTopY: viewport.visibleTopY,
            visibleHeight: viewport.visibleHeight,
            minContentOffsetY: viewport.minContentOffsetY,
            maxContentOffsetY: viewport.maxContentOffsetY
        )
    }

    private func subscribeToKeyboardNotifications() {
        guard keyboardObserverTokens.isEmpty else { return }
        let center = NotificationCenter.default
        let notifications: [Notification.Name] = [
            UIResponder.keyboardWillChangeFrameNotification,
            UIResponder.keyboardDidChangeFrameNotification,
            UIResponder.keyboardWillHideNotification
        ]
        keyboardObserverTokens = notifications.map { name in
            center.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                self?.handleKeyboardFrameNotification(notification)
            }
        }
    }

    private func unsubscribeFromKeyboardNotifications() {
        let center = NotificationCenter.default
        keyboardObserverTokens.forEach(center.removeObserver)
        keyboardObserverTokens.removeAll()
    }

    private func handleKeyboardFrameNotification(_ notification: Notification) {
        let keyboardInset: CGFloat
        if notification.name == UIResponder.keyboardWillHideNotification {
            keyboardInset = 0
        } else {
            keyboardInset = keyboardOverlapInset(from: notification)
        }

        let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval ?? 0
        let curve = notification.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 0
        let options = UIView.AnimationOptions(rawValue: curve << 16)
        setManagedKeyboardAvoidanceBottomInset(
            keyboardInset,
            reason: notification.name.rawValue,
            duration: duration,
            options: options
        )
    }

    private func keyboardOverlapInset(from notification: Notification) -> CGFloat {
        guard let window,
              let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return 0
        }
        let keyboardFrameInWindow = window.convert(endFrame, from: window.screen.coordinateSpace)
        let keyboardFrameInView = convert(keyboardFrameInWindow, from: window)
        guard keyboardFrameInView.intersects(bounds) else { return 0 }
        let overlap = bounds.maxY - max(bounds.minY, keyboardFrameInView.minY)
        return max(0, overlap - safeAreaInsets.bottom)
    }

    private func setManagedKeyboardAvoidanceBottomInset(
        _ inset: CGFloat,
        reason: String,
        duration: TimeInterval = 0,
        options: UIView.AnimationOptions = []
    ) {
        let apply = { [weak self] in
            guard let self else { return }
            self.applyManagedKeyboardAvoidanceBottomInset(inset, reason: reason)
        }

        if duration > 0 {
            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: options.union(.beginFromCurrentState),
                animations: apply
            )
        } else {
            apply()
        }
    }

    private func applyManagedKeyboardAvoidanceBottomInset(_ inset: CGFloat, reason: String) {
        let nextInset = max(0, inset)
        guard abs(nextInset - managedKeyboardAvoidanceBottomInset) > 0.5 else {
            invalidateRenderedMarkdownIfViewportChanged(reason: "keyboardFrameUnchanged", force: true)
            return
        }

        let baseBottomInset = max(
            0,
            contentInset.bottom - managedCaretCenteringBottomInset - managedKeyboardAvoidanceBottomInset
        )
        managedKeyboardAvoidanceBottomInset = nextInset
        contentInset.bottom = baseBottomInset + managedCaretCenteringBottomInset + managedKeyboardAvoidanceBottomInset
        scrollIndicatorInsets.bottom = contentInset.bottom
        invalidateRenderedMarkdownIfViewportChanged(reason: "keyboardInsetChanged", force: true)
        scheduleMinimalRevealSelectionInVisibleRect(reason: "keyboardFrameChange")
        markdownEditorUIKitLogger.debug(
            "Keyboard avoidance inset updated. reason=\(reason, privacy: .public), inset=\(nextInset, privacy: .public), contentInsetBottom=\(self.contentInset.bottom, privacy: .public), contentOffsetY=\(self.contentOffset.y, privacy: .public)"
        )
    }

    private func publishCaretCenteringDebug(
        reason: String,
        policy: MarkdownCaretRevealPolicy,
        selection: NSRange,
        caretMidY: CGFloat,
        scrollY: CGFloat,
        visibleHeight: CGFloat
    ) {
        let visibleMidY = scrollY + (visibleHeight / 2)
        let delta = caretMidY - visibleMidY
        NotificationCenter.default.post(
            name: Self.caretCenteringDebugNotification,
            object: self,
            userInfo: [
                "reason": reason,
                "selectionLocation": selection.location,
                "selectionLength": selection.length,
                "caretMidY": Double(caretMidY),
                "scrollY": Double(scrollY),
                "visibleHeight": Double(visibleHeight),
                "delta": Double(delta),
                "policy": CaretRevealPlanner.debugName(for: policy)
            ]
        )
    }

    func publishEditorDebug(reason: String, includeFenceState: Bool = true) {
        let currentText = text ?? ""
        var userInfo: [String: Any] = [
            "reason": reason,
            "selectionLocation": selectedRange.location,
            "selectionLength": selectedRange.length,
            "textLength": (currentText as NSString).length,
            "isFirstResponder": isFirstResponder,
            "containsFence": includeFenceState && currentText.contains("```"),
            "textLayoutManagerAvailable": textLayoutManager != nil,
            "layoutBridge": String(describing: type(of: markdownLayoutBridge))
        ]
        if shouldPublishLayoutBridgeDebug {
            userInfo.merge(layoutBridgeDebugUserInfo(), uniquingKeysWith: { _, new in new })
        }
        NotificationCenter.default.post(
            name: Self.editorDebugNotification,
            object: self,
            userInfo: userInfo
        )
    }

    private var shouldPublishLayoutBridgeDebug: Bool {
        ProcessInfo.processInfo.arguments.contains { argument in
            argument.hasPrefix("--ui-testing")
        }
    }

    private func layoutBridgeDebugUserInfo() -> [String: Any] {
        let bridge = markdownLayoutBridge
        let documentLength = bridge.documentLength
        guard documentLength > 0 else {
            return [
                "layoutBridgeDocumentLength": documentLength,
                "layoutBridgeVisibleRangeAvailable": false,
                "layoutBridgeContentRectAvailable": false,
                "layoutBridgeHitTestAvailable": false,
                "layoutBridgeLineFragmentCount": 0
            ]
        }

        let visibleRange = bridge.visibleCharacterRange(in: bounds)
        let geometryRange = visibleRange ?? NSRange(location: 0, length: documentLength)
        let lineFragments = bridge.lineFragments(for: geometryRange)
        let contentRect = bridge.contentRect(for: geometryRange)
        let hitRect = lineFragments.first?.usedRect ?? contentRect
        let hitIndex = hitRect.flatMap { rect -> Int? in
            guard rect.midX.isFinite, rect.midY.isFinite else { return nil }
            return bridge.characterIndex(at: CGPoint(x: rect.midX, y: rect.midY))
        }

        return [
            "layoutBridgeDocumentLength": documentLength,
            "layoutBridgeVisibleRangeAvailable": visibleRange != nil,
            "layoutBridgeContentRectAvailable": contentRect != nil,
            "layoutBridgeHitTestAvailable": hitIndex != nil,
            "layoutBridgeLineFragmentCount": lineFragments.count
        ]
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
        return MarkdownUIKitAttributedStringPasteConverter(attributed: attributed).render()
    }
}

private struct MarkdownUIKitAttributedStringPasteConverter {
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
            if let level = headingLevel(for: contentRange) {
                paragraphs.append("\(String(repeating: "#", count: level)) \(lineText.trimmingCharacters(in: .whitespacesAndNewlines))")
            } else {
                paragraphs.append(inlineMarkdown(in: contentRange))
            }
            location = NSMaxRange(paragraphRange)
        }
        return paragraphs.isEmpty ? attributed.string : paragraphs.joined(separator: "\n\n")
    }

    private func headingLevel(for range: NSRange) -> Int? {
        var maxFontSize: CGFloat = 0
        var hasBold = false
        attributed.enumerateAttributes(in: range, options: []) { attributes, _, _ in
            guard let font = attributes[.font] as? UIFont else { return }
            maxFontSize = max(maxFontSize, font.pointSize)
            hasBold = hasBold || font.fontDescriptor.symbolicTraits.contains(.traitBold)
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
            let font = attributes[.font] as? UIFont
            let traits = font?.fontDescriptor.symbolicTraits ?? []
            let isCode = font?.fontName.lowercased().contains("mono") == true
                || font?.fontName.lowercased().contains("menlo") == true
                || font?.fontName.lowercased().contains("courier") == true
            if isCode {
                let marker = text.contains("`") ? "``" : "`"
                text = marker + text + marker
            } else {
                if traits.contains(.traitBold) {
                    text = "**\(text)**"
                }
                if traits.contains(.traitItalic) {
                    text = "*\(text)*"
                }
            }

            if let url = attributes[.link] as? URL {
                text = "[\(text)](\(url.absoluteString))"
            } else if let urlString = attributes[.link] as? String, !urlString.isEmpty {
                text = "[\(text)](\(urlString))"
            }
            output += text
        }
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension MarkdownParagraphAlignment {
    var uiKitTextAlignment: NSTextAlignment {
        switch self {
        case .natural:
            return .natural
        case .left:
            return .left
        case .center:
            return .center
        case .right:
            return .right
        case .justified:
            return .justified
        }
    }
}
#endif
