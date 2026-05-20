import CoreGraphics
import Foundation

public struct MarkdownLineFragment: Equatable {
    public var characterRange: NSRange
    public var usedRect: CGRect
    public var typographicBounds: CGRect

    public init(
        characterRange: NSRange,
        usedRect: CGRect,
        typographicBounds: CGRect
    ) {
        self.characterRange = characterRange
        self.usedRect = usedRect
        self.typographicBounds = typographicBounds
    }
}

public protocol MarkdownTextLayoutBridge: AnyObject {
    var documentLength: Int { get }
    var viewportBounds: CGRect { get }

    func ensureLayout(for characterRange: NSRange)
    func visibleCharacterRange(in viewport: CGRect) -> NSRange?
    func caretRect(for characterRange: NSRange) -> CGRect?
    func contentRect(for characterRange: NSRange) -> CGRect?
    func lineFragments(for characterRange: NSRange) -> [MarkdownLineFragment]
    func characterIndex(at contentPoint: CGPoint) -> Int?
}
