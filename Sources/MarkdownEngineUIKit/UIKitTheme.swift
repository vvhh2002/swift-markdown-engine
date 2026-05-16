#if canImport(UIKit)
import UIKit
import MarkdownEngineCore

public struct UIKitTheme {
    public var bodyText: UIColor
    public var mutedText: UIColor
    public var disabledText: UIColor
    public var headingMarker: UIColor
    public var link: UIColor
    public var codeBlockBackground: UIColor
    public var findMatchHighlight: UIColor
    public var findCurrentMatchHighlight: UIColor
    public var syntaxTokenColors: [String: UIColor]

    public init(
        bodyText: UIColor = .label,
        mutedText: UIColor = .secondaryLabel,
        disabledText: UIColor = .tertiaryLabel,
        headingMarker: UIColor = .systemGray,
        link: UIColor = .link,
        codeBlockBackground: UIColor = .secondarySystemBackground,
        findMatchHighlight: UIColor = .systemYellow,
        findCurrentMatchHighlight: UIColor = .systemYellow,
        syntaxTokenColors: [String: UIColor] = [:]
    ) {
        self.bodyText = bodyText
        self.mutedText = mutedText
        self.disabledText = disabledText
        self.headingMarker = headingMarker
        self.link = link
        self.codeBlockBackground = codeBlockBackground
        self.findMatchHighlight = findMatchHighlight
        self.findCurrentMatchHighlight = findCurrentMatchHighlight
        self.syntaxTokenColors = syntaxTokenColors
    }

    public static let `default` = UIKitTheme()
}

public struct MarkdownEditorBus: Sendable {
    public var applyBoldRequest: Notification.Name?
    public var applyItalicRequest: Notification.Name?
    public var applyInlineCodeRequest: Notification.Name?
    public var applyCodeBlockRequest: Notification.Name?
    public var applyLinkRequest: Notification.Name?
    public var applyWikiLinkRequest: Notification.Name?
    public var applyHeadingRequest: Notification.Name?
    public var applyListRequest: Notification.Name?
    public var applyTaskCheckboxToggleRequest: Notification.Name?
    public var applyTableEditRequest: Notification.Name?
    public var selectionBoldDidChange: Notification.Name?
    public var selectionItalicDidChange: Notification.Name?
    public var selectionInlineCodeDidChange: Notification.Name?
    public var selectionCodeBlockDidChange: Notification.Name?
    public var selectionLinkDidChange: Notification.Name?
    public var selectionWikiLinkDidChange: Notification.Name?
    public var selectionHeadingDidChange: Notification.Name?
    public var selectionListDidChange: Notification.Name?
    public var selectionTaskCheckboxAvailabilityDidChange: Notification.Name?
    public var selectionTableEditAvailabilityDidChange: Notification.Name?
    public var findScrollToRange: Notification.Name?
    public var findClearHighlights: Notification.Name?

    public init(
        applyBoldRequest: Notification.Name? = nil,
        applyItalicRequest: Notification.Name? = nil,
        applyInlineCodeRequest: Notification.Name? = nil,
        applyCodeBlockRequest: Notification.Name? = nil,
        applyLinkRequest: Notification.Name? = nil,
        applyWikiLinkRequest: Notification.Name? = nil,
        applyHeadingRequest: Notification.Name? = nil,
        applyListRequest: Notification.Name? = nil,
        applyTaskCheckboxToggleRequest: Notification.Name? = nil,
        applyTableEditRequest: Notification.Name? = nil,
        selectionBoldDidChange: Notification.Name? = nil,
        selectionItalicDidChange: Notification.Name? = nil,
        selectionInlineCodeDidChange: Notification.Name? = nil,
        selectionCodeBlockDidChange: Notification.Name? = nil,
        selectionLinkDidChange: Notification.Name? = nil,
        selectionWikiLinkDidChange: Notification.Name? = nil,
        selectionHeadingDidChange: Notification.Name? = nil,
        selectionListDidChange: Notification.Name? = nil,
        selectionTaskCheckboxAvailabilityDidChange: Notification.Name? = nil,
        selectionTableEditAvailabilityDidChange: Notification.Name? = nil,
        findScrollToRange: Notification.Name? = nil,
        findClearHighlights: Notification.Name? = nil
    ) {
        self.applyBoldRequest = applyBoldRequest
        self.applyItalicRequest = applyItalicRequest
        self.applyInlineCodeRequest = applyInlineCodeRequest
        self.applyCodeBlockRequest = applyCodeBlockRequest
        self.applyLinkRequest = applyLinkRequest
        self.applyWikiLinkRequest = applyWikiLinkRequest
        self.applyHeadingRequest = applyHeadingRequest
        self.applyListRequest = applyListRequest
        self.applyTaskCheckboxToggleRequest = applyTaskCheckboxToggleRequest
        self.applyTableEditRequest = applyTableEditRequest
        self.selectionBoldDidChange = selectionBoldDidChange
        self.selectionItalicDidChange = selectionItalicDidChange
        self.selectionInlineCodeDidChange = selectionInlineCodeDidChange
        self.selectionCodeBlockDidChange = selectionCodeBlockDidChange
        self.selectionLinkDidChange = selectionLinkDidChange
        self.selectionWikiLinkDidChange = selectionWikiLinkDidChange
        self.selectionHeadingDidChange = selectionHeadingDidChange
        self.selectionListDidChange = selectionListDidChange
        self.selectionTaskCheckboxAvailabilityDidChange = selectionTaskCheckboxAvailabilityDidChange
        self.selectionTableEditAvailabilityDidChange = selectionTableEditAvailabilityDidChange
        self.findScrollToRange = findScrollToRange
        self.findClearHighlights = findClearHighlights
    }

    public static let `default` = MarkdownEditorBus()
}

/// Optional UIKit-side hook for syntax highlighters that need the host view's
/// current color appearance before producing token spans.
public protocol UIKitUserInterfaceStyleAwareSyntaxHighlighter: SyntaxHighlightingService {
    func updateUserInterfaceStyle(_ style: UIUserInterfaceStyle)
}

/// Optional UIKit-side hook for syntax highlighters that can notify the editor
/// when their appearance source changes outside normal UIKit trait updates.
public protocol SyntaxHighlightingAppearanceObservable: SyntaxHighlightingService {
    var appearanceDidChangeNotification: Notification.Name? { get }
}

public protocol EmbeddedImageProvider: Sendable {
    func image(for reference: EmbeddedImageRequest) -> UIImage?
    func fingerprint() -> AnyHashable
}

public struct NoOpEmbeddedImageProvider: EmbeddedImageProvider {
    public init() {}
    public func image(for reference: EmbeddedImageRequest) -> UIImage? { nil }
    public func fingerprint() -> AnyHashable { 0 }
}

public protocol LatexRenderer: Sendable {
    func render(latex: String, fontSize: CGFloat, theme: UIKitTheme) -> UIKitLatexRenderResult?
}

public struct UIKitLatexRenderResult {
    public let image: UIImage
    public let size: CGSize
    public let baselineOffset: CGFloat

    public init(image: UIImage, size: CGSize, baselineOffset: CGFloat) {
        self.image = image
        self.size = size
        self.baselineOffset = baselineOffset
    }
}

public struct NoOpLatexRenderer: LatexRenderer {
    public init() {}
    public func render(latex: String, fontSize: CGFloat, theme: UIKitTheme) -> UIKitLatexRenderResult? { nil }
}

public protocol MermaidDiagramRenderer: Sendable {
    func render(diagram: MermaidDiagramRequest, theme: UIKitTheme) -> UIKitMermaidRenderResult?
}

public struct UIKitMermaidRenderResult {
    public let image: UIImage
    public let size: CGSize

    public init(image: UIImage, size: CGSize) {
        self.image = image
        self.size = size
    }
}

public struct NoOpMermaidDiagramRenderer: MermaidDiagramRenderer {
    public init() {}
    public func render(diagram: MermaidDiagramRequest, theme: UIKitTheme) -> UIKitMermaidRenderResult? { nil }
}

public struct MarkdownEditorServices {
    public var wikiLinks: any WikiLinkResolver
    public var syntaxHighlighter: any SyntaxHighlightingService
    public var bus: MarkdownEditorBus
    public var images: any EmbeddedImageProvider
    public var latex: any LatexRenderer
    public var diagrams: any MermaidDiagramRenderer

    public init(
        wikiLinks: any WikiLinkResolver = NoOpWikiLinkResolver(),
        syntaxHighlighter: any SyntaxHighlightingService = NoOpSyntaxHighlightingService(),
        bus: MarkdownEditorBus = .default,
        images: any EmbeddedImageProvider = NoOpEmbeddedImageProvider(),
        latex: any LatexRenderer = NoOpLatexRenderer(),
        diagrams: any MermaidDiagramRenderer = NoOpMermaidDiagramRenderer()
    ) {
        self.wikiLinks = wikiLinks
        self.syntaxHighlighter = syntaxHighlighter
        self.bus = bus
        self.images = images
        self.latex = latex
        self.diagrams = diagrams
    }

    public static let `default` = MarkdownEditorServices()
}

public struct MarkdownEditorConfiguration {
    public var core: MarkdownCoreConfiguration
    public var theme: UIKitTheme
    public var services: MarkdownEditorServices

    public init(
        core: MarkdownCoreConfiguration = .default,
        theme: UIKitTheme = .default,
        services: MarkdownEditorServices = .default
    ) {
        self.core = core
        self.theme = theme
        self.services = services
    }

    public static let `default` = MarkdownEditorConfiguration()
}

public enum UIKitMarkdownLink {
    public static let wikiLinkScheme = "markdownengine-wikilink"

    static func wikiLinkURL(id: String) -> URL? {
        guard let encodedID = id.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) else {
            return nil
        }
        return URL(string: "\(wikiLinkScheme)://\(encodedID)")
    }

    static func wikiLinkID(from url: URL) -> String? {
        guard url.scheme == wikiLinkScheme else { return nil }
        return url.host?.removingPercentEncoding
    }
}
#endif
