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
    public var syntaxTokenColors: [String: UIColor]

    public init(
        bodyText: UIColor = .label,
        mutedText: UIColor = .secondaryLabel,
        disabledText: UIColor = .tertiaryLabel,
        headingMarker: UIColor = .systemGray,
        link: UIColor = .link,
        codeBlockBackground: UIColor = .secondarySystemBackground,
        syntaxTokenColors: [String: UIColor] = [:]
    ) {
        self.bodyText = bodyText
        self.mutedText = mutedText
        self.disabledText = disabledText
        self.headingMarker = headingMarker
        self.link = link
        self.codeBlockBackground = codeBlockBackground
        self.syntaxTokenColors = syntaxTokenColors
    }

    public static let `default` = UIKitTheme()
}

public struct MarkdownEditorServices {
    public var wikiLinks: any WikiLinkResolver
    public var syntaxHighlighter: any SyntaxHighlightingService

    public init(
        wikiLinks: any WikiLinkResolver = NoOpWikiLinkResolver(),
        syntaxHighlighter: any SyntaxHighlightingService = NoOpSyntaxHighlightingService()
    ) {
        self.wikiLinks = wikiLinks
        self.syntaxHighlighter = syntaxHighlighter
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
