#if canImport(UIKit)
import UIKit
@_exported import MarkdownEngineCore

public struct UIKitTheme {
    public var bodyText: UIColor
    public var mutedText: UIColor
    public var disabledText: UIColor
    public var headingMarker: UIColor
    public var link: UIColor
    public var inlineCodeText: UIColor
    public var inlineCodeBackground: UIColor
    public var codeBlockBackground: UIColor
    public var blockQuoteBackground: UIColor
    public var blockQuoteBar: UIColor
    public var tableBorder: UIColor
    public var tableHeaderBackground: UIColor
    public var tableAlternateRowBackground: UIColor
    public var horizontalRule: UIColor
    public var highlightBackground: UIColor
    public var tableHeaderFontWeight: CGFloat
    public var findMatchHighlight: UIColor
    public var findCurrentMatchHighlight: UIColor
    public var strikethroughColor: UIColor
    public var syntaxTokenColors: [String: UIColor]

    public init(
        bodyText: UIColor = .label,
        mutedText: UIColor = .secondaryLabel,
        disabledText: UIColor = .tertiaryLabel,
        headingMarker: UIColor = .systemGray,
        link: UIColor = .link,
        inlineCodeText: UIColor = .label,
        inlineCodeBackground: UIColor = .secondarySystemBackground,
        codeBlockBackground: UIColor = .secondarySystemBackground,
        blockQuoteBackground: UIColor = .clear,
        blockQuoteBar: UIColor = .secondaryLabel,
        tableBorder: UIColor = .separator,
        tableHeaderBackground: UIColor = UIColor.separator.withAlphaComponent(0.10),
        tableAlternateRowBackground: UIColor = .clear,
        horizontalRule: UIColor = .separator,
        highlightBackground: UIColor = UIColor.systemYellow.withAlphaComponent(0.35),
        tableHeaderFontWeight: CGFloat = 0.4,
        findMatchHighlight: UIColor = .systemYellow,
        findCurrentMatchHighlight: UIColor = .systemYellow,
        strikethroughColor: UIColor = .label,
        syntaxTokenColors: [String: UIColor] = [:]
    ) {
        self.bodyText = bodyText
        self.mutedText = mutedText
        self.disabledText = disabledText
        self.headingMarker = headingMarker
        self.link = link
        self.inlineCodeText = inlineCodeText
        self.inlineCodeBackground = inlineCodeBackground
        self.codeBlockBackground = codeBlockBackground
        self.blockQuoteBackground = blockQuoteBackground
        self.blockQuoteBar = blockQuoteBar
        self.tableBorder = tableBorder
        self.tableHeaderBackground = tableHeaderBackground
        self.tableAlternateRowBackground = tableAlternateRowBackground
        self.horizontalRule = horizontalRule
        self.highlightBackground = highlightBackground
        self.tableHeaderFontWeight = tableHeaderFontWeight
        self.findMatchHighlight = findMatchHighlight
        self.findCurrentMatchHighlight = findCurrentMatchHighlight
        self.strikethroughColor = strikethroughColor
        self.syntaxTokenColors = syntaxTokenColors
    }

    public static let `default` = UIKitTheme()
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
    func image(for reference: MarkdownImageRequest) -> UIImage?
    func fingerprint() -> AnyHashable
    var imageDidChangeNotification: Notification.Name? { get }
}

public struct NoOpEmbeddedImageProvider: EmbeddedImageProvider {
    public init() {}
    public func image(for reference: EmbeddedImageRequest) -> UIImage? { nil }
    public func image(for reference: MarkdownImageRequest) -> UIImage? { nil }
    public func fingerprint() -> AnyHashable { 0 }
}

public extension EmbeddedImageProvider {
    func image(for reference: MarkdownImageRequest) -> UIImage? { nil }
    var imageDidChangeNotification: Notification.Name? { nil }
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
    func fingerprint() -> AnyHashable
    var renderDidChangeNotification: Notification.Name? { get }
}

public typealias MarkdownDiagramRenderer = MermaidDiagramRenderer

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

public extension MermaidDiagramRenderer {
    func fingerprint() -> AnyHashable { 0 }
    var renderDidChangeNotification: Notification.Name? { nil }
}

public struct MarkdownEditorServices {
    public var wikiLinks: any WikiLinkResolver
    public var syntaxHighlighter: any SyntaxHighlightingService
    public var bus: MarkdownEditorBus
    public var images: any EmbeddedImageProvider
    public var latex: any LatexRenderer
    public var diagrams: any MermaidDiagramRenderer
    public var completions: any MarkdownCompletionProvider
    public var emoji: any EmojiShortcodeResolver
    public var imagePaths: any MarkdownImagePathResolver

    public init(
        wikiLinks: any WikiLinkResolver = NoOpWikiLinkResolver(),
        syntaxHighlighter: any SyntaxHighlightingService = NoOpSyntaxHighlightingService(),
        bus: MarkdownEditorBus = .default,
        images: any EmbeddedImageProvider = NoOpEmbeddedImageProvider(),
        latex: any LatexRenderer = NoOpLatexRenderer(),
        diagrams: any MermaidDiagramRenderer = NoOpMermaidDiagramRenderer(),
        completions: any MarkdownCompletionProvider = NoOpMarkdownCompletionProvider(),
        emoji: any EmojiShortcodeResolver = NoOpEmojiShortcodeResolver(),
        imagePaths: any MarkdownImagePathResolver = MarkdownDefaultImagePathResolver()
    ) {
        self.wikiLinks = wikiLinks
        self.syntaxHighlighter = syntaxHighlighter
        self.bus = bus
        self.images = images
        self.latex = latex
        self.diagrams = diagrams
        self.completions = completions
        self.emoji = emoji
        self.imagePaths = imagePaths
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
