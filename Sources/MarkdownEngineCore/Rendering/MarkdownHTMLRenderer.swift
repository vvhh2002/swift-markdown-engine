//
//  MarkdownHTMLRenderer.swift
//  MarkdownEngineCore
//
//  AST-backed HTML rendering for export and rich clipboard interop.
//

import Foundation

public enum MarkdownHTMLRenderTheme: String, Sendable, Hashable {
    case `default`
    case dark
}

public struct MarkdownHTMLTheme: Sendable, Equatable {
    public var colorScheme: String
    public var background: String
    public var bodyText: String
    public var mutedText: String
    public var link: String
    public var inlineCodeText: String
    public var inlineCodeBackground: String
    public var codeBlockBackground: String
    public var blockQuoteBackground: String
    public var blockQuoteBar: String
    public var tableBorder: String
    public var tableHeaderBackground: String
    public var highlightBackground: String
    public var horizontalRule: String

    public init(
        colorScheme: String = "light dark",
        background: String = "Canvas",
        bodyText: String = "CanvasText",
        mutedText: String = "color-mix(in srgb, CanvasText 68%, Canvas)",
        link: String = "LinkText",
        inlineCodeText: String = "CanvasText",
        inlineCodeBackground: String = "color-mix(in srgb, CanvasText 8%, Canvas)",
        codeBlockBackground: String = "color-mix(in srgb, CanvasText 8%, Canvas)",
        blockQuoteBackground: String = "color-mix(in srgb, CanvasText 5%, Canvas)",
        blockQuoteBar: String = "color-mix(in srgb, CanvasText 25%, Canvas)",
        tableBorder: String = "color-mix(in srgb, CanvasText 18%, Canvas)",
        tableHeaderBackground: String = "color-mix(in srgb, CanvasText 7%, Canvas)",
        highlightBackground: String = "Mark",
        horizontalRule: String = "color-mix(in srgb, CanvasText 28%, Canvas)"
    ) {
        self.colorScheme = colorScheme
        self.background = background
        self.bodyText = bodyText
        self.mutedText = mutedText
        self.link = link
        self.inlineCodeText = inlineCodeText
        self.inlineCodeBackground = inlineCodeBackground
        self.codeBlockBackground = codeBlockBackground
        self.blockQuoteBackground = blockQuoteBackground
        self.blockQuoteBar = blockQuoteBar
        self.tableBorder = tableBorder
        self.tableHeaderBackground = tableHeaderBackground
        self.highlightBackground = highlightBackground
        self.horizontalRule = horizontalRule
    }

    public init(renderTheme: MarkdownHTMLRenderTheme) {
        switch renderTheme {
        case .default:
            self.init()
        case .dark:
            self.init(
                colorScheme: "dark",
                background: "#1f1f1f",
                bodyText: "#f2f2f2",
                mutedText: "#b8b8b8",
                link: "#75b7ff",
                inlineCodeText: "#f2f2f2",
                inlineCodeBackground: "#343434",
                codeBlockBackground: "#2b2b2b",
                blockQuoteBackground: "#282828",
                blockQuoteBar: "#6f6f6f",
                tableBorder: "#555555",
                tableHeaderBackground: "#303030",
                highlightBackground: "#6f5f00",
                horizontalRule: "#646464"
            )
        }
    }

    public var cssVariables: String {
        """
        color-scheme: \(colorScheme);
        --inchnote-background: \(background);
        --inchnote-body-text: \(bodyText);
        --inchnote-muted-text: \(mutedText);
        --inchnote-link: \(link);
        --inchnote-inline-code-text: \(inlineCodeText);
        --inchnote-inline-code-background: \(inlineCodeBackground);
        --inchnote-code-block-background: \(codeBlockBackground);
        --inchnote-blockquote-background: \(blockQuoteBackground);
        --inchnote-blockquote-bar: \(blockQuoteBar);
        --inchnote-table-border: \(tableBorder);
        --inchnote-table-header-background: \(tableHeaderBackground);
        --inchnote-highlight-background: \(highlightBackground);
        --inchnote-horizontal-rule: \(horizontalRule);
        """
    }
}

public protocol DiagramRenderer: Sendable {
    func renderSVG(request: MermaidDiagramRequest, theme: MarkdownHTMLRenderTheme) throws -> String
}

public protocol MarkdownHTMLLatexRenderer: Sendable {
    func renderHTML(latex: String, displayMode: Bool, theme: MarkdownHTMLRenderTheme) throws -> String
}

public struct MarkdownHTMLRenderOptions: Sendable {
    public var theme: MarkdownHTMLRenderTheme
    public var documentURL: URL?
    public var imageResolver: any MarkdownImagePathResolver
    public var diagramRenderer: (any DiagramRenderer)?
    public var latexRenderer: (any MarkdownHTMLLatexRenderer)?
    public var safeHTMLPolicy: MarkdownSafeHTMLPolicy
    public var htmlTheme: MarkdownHTMLTheme
    public var includeTOC: Bool
    public var includeFootnotes: Bool

    public init(
        theme: MarkdownHTMLRenderTheme = .default,
        documentURL: URL? = nil,
        imageResolver: any MarkdownImagePathResolver = MarkdownDefaultImagePathResolver(),
        diagramRenderer: (any DiagramRenderer)? = nil,
        latexRenderer: (any MarkdownHTMLLatexRenderer)? = nil,
        safeHTMLPolicy: MarkdownSafeHTMLPolicy = .markdownEditorCompatible,
        htmlTheme: MarkdownHTMLTheme? = nil,
        includeTOC: Bool = true,
        includeFootnotes: Bool = true
    ) {
        self.theme = theme
        self.documentURL = documentURL
        self.imageResolver = imageResolver
        self.diagramRenderer = diagramRenderer
        self.latexRenderer = latexRenderer
        self.safeHTMLPolicy = safeHTMLPolicy
        self.htmlTheme = htmlTheme ?? MarkdownHTMLTheme(renderTheme: theme)
        self.includeTOC = includeTOC
        self.includeFootnotes = includeFootnotes
    }
}

public enum MarkdownSafeHTMLNode: Sendable, Equatable {
    case text(String)
    case tag(MarkdownSafeHTMLTag)
}

public struct MarkdownSafeHTMLTag: Sendable, Equatable {
    public let name: String
    public let attributes: [String: String]
    public let isClosing: Bool
    public let isSelfClosing: Bool

    public init?(_ raw: String) {
        guard raw.hasPrefix("<"), raw.hasSuffix(">") else { return nil }
        var body = String(raw.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        isClosing = body.hasPrefix("/")
        if isClosing {
            body.removeFirst()
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        isSelfClosing = body.hasSuffix("/")
        if isSelfClosing {
            body.removeLast()
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let name = body.prefix { $0.isLetter || $0.isNumber || $0 == "-" }
        guard !name.isEmpty else { return nil }
        self.name = name.lowercased()
        self.attributes = Self.parseAttributes(String(body.dropFirst(name.count)))
    }

    private static func parseAttributes(_ raw: String) -> [String: String] {
        let regex = try! NSRegularExpression(
            pattern: #"\b([A-Za-z_:][-A-Za-z0-9_:.]*)\s*(?:=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?"#,
            options: [.caseInsensitive]
        )
        let nsRaw = raw as NSString
        var attributes: [String: String] = [:]
        for match in regex.matches(in: raw, options: [], range: NSRange(location: 0, length: nsRaw.length)) {
            let nameRange = match.range(at: 1)
            guard nameRange.location != NSNotFound else { continue }
            let valueRange = [match.range(at: 2), match.range(at: 3), match.range(at: 4)]
                .first { $0.location != NSNotFound }
            let name = nsRaw.substring(with: nameRange).lowercased()
            attributes[name] = valueRange.map { nsRaw.substring(with: $0) } ?? ""
        }
        return attributes
    }
}

public struct MarkdownSafeHTMLTokenizer: Sendable {
    public var rawHTML: String

    public init(rawHTML: String) {
        self.rawHTML = rawHTML
    }

    public func tokenize() -> [MarkdownSafeHTMLNode] {
        let nsRaw = rawHTML as NSString
        let tagRegex = try! NSRegularExpression(
            pattern: #"</?[A-Za-z][A-Za-z0-9-]*(?:\s[^>]*)?/?>"#,
            options: [.caseInsensitive]
        )
        let matches = tagRegex.matches(
            in: rawHTML,
            options: [],
            range: NSRange(location: 0, length: nsRaw.length)
        )

        var nodes: [MarkdownSafeHTMLNode] = []
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                nodes.append(.text(nsRaw.substring(
                    with: NSRange(location: cursor, length: match.range.location - cursor)
                )))
            }
            let rawTag = nsRaw.substring(with: match.range)
            if let tag = MarkdownSafeHTMLTag(rawTag) {
                nodes.append(.tag(tag))
            } else {
                nodes.append(.text(rawTag))
            }
            cursor = NSMaxRange(match.range)
        }
        if cursor < nsRaw.length {
            nodes.append(.text(nsRaw.substring(
                with: NSRange(location: cursor, length: nsRaw.length - cursor)
            )))
        }
        return nodes
    }
}

public struct MarkdownSafeHTMLSanitizer: Sendable {
    public var policy: MarkdownSafeHTMLPolicy

    public init(policy: MarkdownSafeHTMLPolicy = .markdownEditorCompatible) {
        self.policy = policy
    }

    public func sanitize(_ rawHTML: String) -> String {
        sanitize(nodes: MarkdownSafeHTMLTokenizer(rawHTML: rawHTML).tokenize())
    }

    public func sanitize(nodes: [MarkdownSafeHTMLNode]) -> String {
        var output = ""
        var openTags: [String] = []
        for node in nodes {
            switch node {
            case .text(let text):
                output += Self.escapeHTMLPreservingEntities(text)
            case .tag(let tag):
                output += sanitizedTag(tag, openTags: &openTags)
            }
        }
        while let tag = openTags.popLast() {
            output += "</\(tag)>"
        }
        return output
    }

    private func sanitizedTag(_ tag: MarkdownSafeHTMLTag, openTags: inout [String]) -> String {
        if tag.name == "script" || tag.name == "style" {
            return tag.isClosing ? "&lt;/\(tag.name)&gt;" : "&lt;\(tag.name)&gt;"
        }

        guard policy.allowedTags.contains(tag.name) else {
            return "&lt;\(tag.name)&gt;"
        }

        if tag.isClosing {
            guard let index = openTags.lastIndex(of: tag.name) else {
                return "&lt;/\(tag.name)&gt;"
            }
            var closing = ""
            while openTags.count > index {
                closing += "</\(openTags.removeLast())>"
            }
            return closing
        }

        let attrs = policy.sanitizedAttributes(tag.attributes, tagName: tag.name)
        let isVoid = tag.isSelfClosing || MarkdownSafeHTMLPolicy.voidTags.contains(tag.name)
        if !isVoid {
            openTags.append(tag.name)
        }
        return "<\(tag.name)\(attrs)>"
    }

    private static func escapeHTMLPreservingEntities(_ text: String) -> String {
        let nsText = text as NSString
        let entityRegex = try! NSRegularExpression(
            pattern: #"&(?:#[0-9]+|#x[0-9A-Fa-f]+|[A-Za-z][A-Za-z0-9]+);"#,
            options: []
        )
        let matches = entityRegex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        var cursor = 0
        var escaped = ""
        for match in matches {
            if match.range.location > cursor {
                escaped += MarkdownHTMLRenderer.escapeHTML(nsText.substring(
                    with: NSRange(location: cursor, length: match.range.location - cursor)
                ))
            }
            escaped += nsText.substring(with: match.range)
            cursor = NSMaxRange(match.range)
        }
        if cursor < nsText.length {
            escaped += MarkdownHTMLRenderer.escapeHTML(nsText.substring(
                with: NSRange(location: cursor, length: nsText.length - cursor)
            ))
        }
        return escaped
    }
}

public struct MarkdownSafeHTMLPolicy: Sendable, Equatable {
    public var allowedTags: Set<String>
    public var allowedAttributes: Set<String>
    public var allowedURLSchemes: Set<String>
    public var allowedStyleProperties: Set<String>

    public init(
        allowedTags: Set<String>,
        allowedAttributes: Set<String>,
        allowedURLSchemes: Set<String>,
        allowedStyleProperties: Set<String>
    ) {
        self.allowedTags = Set(allowedTags.map { $0.lowercased() })
        self.allowedAttributes = Set(allowedAttributes.map { $0.lowercased() })
        self.allowedURLSchemes = Set(allowedURLSchemes.map { $0.lowercased() })
        self.allowedStyleProperties = Set(allowedStyleProperties.map { $0.lowercased() })
    }

    public static let markdownEditorCompatible = MarkdownSafeHTMLPolicy(
        allowedTags: [
            "a", "abbr", "audio", "b", "blockquote", "br", "code", "dd", "del", "details", "div", "dl", "dt",
            "em", "figcaption", "figure", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "i", "img",
            "iframe",
            "kbd", "li", "mark", "ol", "p", "pre", "rt", "ruby", "s", "span", "strong", "sub",
            "summary", "sup", "table", "tbody", "td", "tfoot", "th", "thead", "tr", "u", "ul", "video"
        ],
        allowedAttributes: [
            "allowfullscreen", "alt", "class", "controls", "height", "href", "id", "open", "poster",
            "src", "style", "title", "width"
        ],
        allowedURLSchemes: ["", "http", "https", "mailto", "file", "data"],
        allowedStyleProperties: [
            "background", "background-color", "color", "font-size", "font-style",
            "font-weight", "text-align", "text-decoration"
        ]
    )

    public func sanitizeHTMLFragment(_ rawHTML: String) -> String {
        MarkdownSafeHTMLSanitizer(policy: self).sanitize(rawHTML)
    }

    func sanitizedAttributes(_ attributes: [String: String], tagName: String) -> String {
        var output: [String] = []
        for (name, value) in attributes.sorted(by: { $0.key < $1.key }) {
            let normalized = name.lowercased()
            guard allowedAttributes.contains(normalized),
                  !normalized.hasPrefix("on") else {
                continue
            }

            if normalized == "href" || normalized == "src" || normalized == "poster" {
                guard isSafeURL(value, tagName: tagName, attributeName: normalized) else { continue }
            }

            let sanitizedValue: String
            if normalized == "style" {
                guard let style = sanitizedStyle(value), !style.isEmpty else { continue }
                sanitizedValue = style
            } else if normalized == "width" || normalized == "height" {
                guard Self.isSafeDimension(value) else { continue }
                sanitizedValue = value
            } else {
                sanitizedValue = value
            }

            if Self.booleanAttributes.contains(normalized), sanitizedValue.isEmpty {
                output.append(normalized)
            } else {
                output.append("\(normalized)=\"\(MarkdownHTMLRenderer.escapeAttribute(sanitizedValue))\"")
            }
        }
        return output.isEmpty ? "" : " " + output.joined(separator: " ")
    }

    public static let voidTags: Set<String> = ["br", "hr", "img"]

    static let booleanAttributes: Set<String> = ["allowfullscreen", "controls", "open"]

    private func sanitizedStyle(_ rawStyle: String) -> String? {
        var declarations: [String] = []
        for declaration in rawStyle.split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1).map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard parts.count == 2 else { continue }
            let property = parts[0].lowercased()
            let value = parts[1]
            guard allowedStyleProperties.contains(property),
                  isSafeCSSValue(value) else {
                continue
            }
            declarations.append("\(property): \(value)")
        }
        return declarations.joined(separator: "; ")
    }

    private func isSafeURL(_ rawURL: String, tagName: String, attributeName: String) -> Bool {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(where: { $0 == "<" || $0 == ">" || $0 == "\"" }) else {
            return false
        }
        if trimmed.hasPrefix("#") || trimmed.hasPrefix("/") || trimmed.hasPrefix("./") || trimmed.hasPrefix("../") {
            return true
        }
        guard let schemeRange = trimmed.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*:"#, options: .regularExpression) else {
            return true
        }
        let scheme = String(trimmed[schemeRange].dropLast()).lowercased()
        if scheme == "data" {
            return tagName == "img" && attributeName == "src" && trimmed.lowercased().hasPrefix("data:image/")
        }
        return allowedURLSchemes.contains(scheme)
    }

    private func isSafeCSSValue(_ value: String) -> Bool {
        let lowercased = value.lowercased()
        guard !lowercased.contains("url("),
              !lowercased.contains("expression"),
              !lowercased.contains("@import"),
              !lowercased.contains("<"),
              !lowercased.contains(">") else {
            return false
        }
        return true
    }

    private static func isSafeDimension(_ value: String) -> Bool {
        value.range(of: #"^\d{1,5}(\.\d{1,2})?(px|%)?$"#, options: .regularExpression) != nil
    }

}

public struct MarkdownHTMLRenderer: Sendable {
    public let document: MarkdownParsedDocument
    public var options: MarkdownHTMLRenderOptions

    private var sourceText: NSString { document.text as NSString }

    public init(document: MarkdownParsedDocument, options: MarkdownHTMLRenderOptions = MarkdownHTMLRenderOptions()) {
        self.document = document
        self.options = options
    }

    public init(markdown: String, options: MarkdownHTMLRenderOptions = MarkdownHTMLRenderOptions()) {
        self.document = MarkdownParsedDocument.parse(markdown)
        self.options = options
    }

    public func renderBody() -> String {
        var renderer = Renderer(document: document, options: options)
        return renderer.renderBody()
    }

    public static func escapeHTML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    public static func escapeAttribute(_ value: String) -> String {
        escapeHTML(value).replacingOccurrences(of: "'", with: "&#39;")
    }

    private struct Renderer {
        let document: MarkdownParsedDocument
        let options: MarkdownHTMLRenderOptions
        let nsText: NSString
        let outline: MarkdownDocumentOutline
        let headingSlugs: [String: String]
        let footnoteDefinitions: [String: MarkdownMarkupNode]
        var renderedFootnoteIDs: [String] = []

        init(document: MarkdownParsedDocument, options: MarkdownHTMLRenderOptions) {
            self.document = document
            self.options = options
            self.nsText = document.text as NSString
            self.outline = MarkdownDocumentOutline(model: document.model)
            self.headingSlugs = Dictionary(uniqueKeysWithValues: MarkdownDocumentOutline(model: document.model).items.map {
                (Self.rangeKey($0.storageRange), $0.slug)
            })
            var definitions: [String: MarkdownMarkupNode] = [:]
            for node in document.markup.descendants(includingSelf: true) {
                if case .footnoteDefinition(let id) = node.kind, definitions[id] == nil {
                    definitions[id] = node
                }
            }
            self.footnoteDefinitions = definitions
        }

        mutating func renderBody() -> String {
            var blocks: [String] = []
            for child in document.markup.children {
                guard shouldRenderMainBlock(child),
                      let html = renderBlock(child),
                      !html.isEmpty else {
                    continue
                }
                blocks.append(html)
            }
            if options.includeFootnotes, !renderedFootnoteIDs.isEmpty {
                blocks.append(renderFootnotes())
            }
            return blocks.joined(separator: "\n")
        }

        private func shouldRenderMainBlock(_ node: MarkdownMarkupNode) -> Bool {
            switch node.kind {
            case .yamlFrontMatter, .footnoteDefinition, .linkReferenceDefinition:
                return false
            default:
                return true
            }
        }

        private mutating func renderBlock(_ node: MarkdownMarkupNode) -> String? {
            switch node.kind {
            case .document:
                return node.children.compactMap { renderBlock($0) }.joined(separator: "\n")
            case .paragraph:
                if let image = singleImageChild(in: node) {
                    return "<figure class=\"markdown-image markdown-image-single\">\(renderImage(image))</figure>"
                }
                return "<p>\(renderInlineContent(in: node.contentRange ?? node.range, nodes: node.children))</p>"
            case .heading(let level):
                let slug = headingSlugs[Self.rangeKey(node.range)] ?? MarkdownHeadingSlugger.slug(for: plainText(in: node.contentRange ?? node.range))
                let body = renderInlineContent(in: node.contentRange ?? node.range, nodes: node.children)
                return "<h\(level) id=\"\(Self.escapeAttribute(slug))\">\(body)</h\(level)>"
            case .tocMarker:
                guard options.includeTOC else { return nil }
                return renderTOC()
            case .pageBreak:
                return "<div class=\"page-break\" role=\"separator\" aria-label=\"Page break\"></div>"
            case .blockQuote:
                return "<blockquote>\(renderInlineBlockBody(node))</blockquote>"
            case .callout(let kind, _):
                let title = "<strong class=\"callout-title\">\(Self.escapeHTML(kind.label))</strong>"
                let body = renderInlineBlockBody(node)
                return "<blockquote class=\"callout callout-\(kind.rawValue)\">\(title)\(body)</blockquote>"
            case .thematicBreak:
                return "<hr>"
            case .htmlBlock:
                if let image = node.children.first(where: { $0.kind == .htmlImage }) {
                    return "<figure class=\"markdown-image markdown-image-single\">\(renderImage(image))</figure>"
                }
                if let media = node.children.first(where: { child in
                    if case .htmlMedia = child.kind { return true }
                    return false
                }) {
                    return renderHTMLMedia(media)
                }
                return options.safeHTMLPolicy.sanitizeHTMLFragment(rawText(in: node.range))
            case .codeBlock(let language):
                return renderCodeBlock(node, language: language)
            case .mermaidBlock:
                return renderDiagramBlock(node)
            case .orderedList(let startIndex, _):
                let start = startIndex == 1 ? "" : " start=\"\(startIndex)\""
                return "<ol\(start)>\n\(node.children.compactMap { renderListItem($0) }.joined(separator: "\n"))\n</ol>"
            case .unorderedList:
                return "<ul>\n\(node.children.compactMap { renderListItem($0) }.joined(separator: "\n"))\n</ul>"
            case .table:
                return renderTable(node)
            case .latexBlock:
                return renderLatexBlock(node)
            default:
                return nil
            }
        }

        private mutating func renderInlineBlockBody(_ node: MarkdownMarkupNode) -> String {
            let body = renderInlineContent(in: node.contentRange ?? node.range, nodes: node.children)
            return body.isEmpty ? "" : "<p>\(body)</p>"
        }

        private mutating func renderListItem(_ node: MarkdownMarkupNode) -> String? {
            guard case .listItem(_, _, _, let checked) = node.kind else { return nil }
            var body = renderInlineContent(in: node.contentRange ?? node.range, nodes: node.children)
            if let checked {
                let state = checked ? " checked" : ""
                body = "<input type=\"checkbox\"\(state) disabled> " + body
            }
            return "<li>\(body)</li>"
        }

        private mutating func renderTable(_ node: MarkdownMarkupNode) -> String {
            let head = node.children.first { $0.kind == .tableHead }
            let body = node.children.first { $0.kind == .tableBody }
            let headHTML = head?.children.compactMap { renderTableRow($0, header: true) }.joined(separator: "\n") ?? ""
            let bodyHTML = body?.children.compactMap { renderTableRow($0, header: false) }.joined(separator: "\n") ?? ""
            let thead = headHTML.isEmpty ? "" : "<thead>\n\(headHTML)\n</thead>"
            let tbody = bodyHTML.isEmpty ? "" : "<tbody>\n\(bodyHTML)\n</tbody>"
            return "<table>\n\(thead)\n\(tbody)\n</table>"
        }

        private mutating func renderTableRow(_ node: MarkdownMarkupNode, header: Bool) -> String? {
            guard case .tableRow = node.kind else { return nil }
            let cells = node.children.compactMap { renderTableCell($0, header: header) }.joined()
            return "<tr>\(cells)</tr>"
        }

        private mutating func renderTableCell(_ node: MarkdownMarkupNode, header: Bool) -> String? {
            guard case .tableCell(_, _, let alignment) = node.kind else { return nil }
            let tag = header ? "th" : "td"
            let align = alignment.htmlAttribute
            let body = renderInlineContent(in: node.contentRange ?? node.range, nodes: node.children)
            return "<\(tag)\(align)>\(body)</\(tag)>"
        }

        private mutating func renderCodeBlock(_ node: MarkdownMarkupNode, language: String?) -> String {
            let code = Self.escapeHTML(rawText(in: node.contentRange ?? node.range))
            let languageClass = language?.trimmingCharacters(in: .whitespacesAndNewlines)
                .nonEmpty
                .map { " class=\"language-\(Self.escapeAttribute($0))\"" } ?? ""
            return "<pre><code\(languageClass)>\(code)</code></pre>"
        }

        private mutating func renderDiagramBlock(_ node: MarkdownMarkupNode) -> String {
            guard let request = node.mermaidDiagramRequest(in: document.text) else {
                return renderCodeBlock(node, language: "mermaid")
            }
            do {
                if let svg = try options.diagramRenderer?.renderSVG(request: request, theme: options.theme) {
                    return "<figure class=\"diagram diagram-\(Self.escapeAttribute(request.kind.cssClass))\">\(svg)</figure>"
                }
            } catch {
                return renderCodeBlock(node, language: request.language)
            }
            return renderCodeBlock(node, language: request.language)
        }

        private mutating func renderLatexBlock(_ node: MarkdownMarkupNode) -> String {
            let latex = rawText(in: node.contentRange ?? node.range).trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                if let html = try options.latexRenderer?.renderHTML(latex: latex, displayMode: true, theme: options.theme) {
                    return html
                }
            } catch {
                return "<pre><code class=\"language-latex\">\(Self.escapeHTML(latex))</code></pre>"
            }
            return "<div class=\"math math-block\">\(Self.escapeHTML(latex))</div>"
        }

        private mutating func renderTOC() -> String {
            guard !outline.items.isEmpty else {
                return "<nav class=\"table-of-contents\"></nav>"
            }
            var html = "<nav class=\"table-of-contents\">\n"
            var currentLevel = 0
            for item in outline.items {
                let level = max(1, item.level)
                while currentLevel < level {
                    html += "<ul>\n"
                    currentLevel += 1
                }
                while currentLevel > level {
                    html += "</ul>\n"
                    currentLevel -= 1
                }
                html += "<li><a href=\"#\(Self.escapeAttribute(item.slug))\">\(Self.escapeHTML(item.title))</a></li>\n"
            }
            while currentLevel > 0 {
                html += "</ul>\n"
                currentLevel -= 1
            }
            html += "</nav>"
            return html
        }

        private mutating func renderFootnotes() -> String {
            var items: [String] = []
            for id in renderedFootnoteIDs {
                guard let definition = footnoteDefinitions[id] else { continue }
                let body = renderInlineContent(in: definition.contentRange ?? definition.range, nodes: definition.children)
                let escapedID = Self.escapeAttribute(id)
                items.append(
                    "<li id=\"fn-\(escapedID)\">\(body) <a class=\"footnote-backref\" href=\"#fnref-\(escapedID)\" aria-label=\"Back to content\">↩</a></li>"
                )
            }
            guard !items.isEmpty else { return "" }
            return "<section class=\"footnotes\">\n<hr>\n<ol>\n\(items.joined(separator: "\n"))\n</ol>\n</section>"
        }

        private mutating func renderInlineContent(in range: NSRange, nodes: [MarkdownMarkupNode]) -> String {
            let contained = nodes
                .filter { Self.contains($0.range, in: range) && $0.range.length > 0 }
                .sorted(by: Self.inlineOrder)
            let end = NSMaxRange(range)
            var cursor = range.location
            var html = ""

            while cursor < end {
                guard let node = contained.first(where: { $0.range.location >= cursor }) else {
                    html += Self.escapeHTML(rawText(in: NSRange(location: cursor, length: end - cursor)))
                    break
                }
                if node.range.location > cursor {
                    html += Self.escapeHTML(rawText(in: NSRange(location: cursor, length: node.range.location - cursor)))
                }
                html += renderInlineNode(node, containingNodes: contained)
                cursor = max(cursor, NSMaxRange(node.range))
            }

            return html
        }

        private mutating func renderInlineNode(
            _ node: MarkdownMarkupNode,
            containingNodes: [MarkdownMarkupNode]
        ) -> String {
            let childNodes = containingNodes.filter { $0.range != node.range && Self.contains($0.range, in: node.contentRange ?? node.range) }
            switch node.kind {
            case .inlineCode:
                return "<code>\(Self.escapeHTML(rawText(in: node.contentRange ?? node.range)))</code>"
            case .emphasis:
                return "<em>\(renderInlineContent(in: node.contentRange ?? node.range, nodes: childNodes))</em>"
            case .strong:
                return "<strong>\(renderInlineContent(in: node.contentRange ?? node.range, nodes: childNodes))</strong>"
            case .strongEmphasis:
                return "<strong><em>\(renderInlineContent(in: node.contentRange ?? node.range, nodes: childNodes))</em></strong>"
            case .strikethrough:
                return "<del>\(renderInlineContent(in: node.contentRange ?? node.range, nodes: childNodes))</del>"
            case .underline:
                return "<u>\(renderInlineContent(in: node.contentRange ?? node.range, nodes: childNodes))</u>"
            case .highlight:
                return "<mark>\(renderInlineContent(in: node.contentRange ?? node.range, nodes: childNodes))</mark>"
            case .subscriptText:
                return "<sub>\(renderInlineContent(in: node.contentRange ?? node.range, nodes: childNodes))</sub>"
            case .superscriptText:
                return "<sup>\(renderInlineContent(in: node.contentRange ?? node.range, nodes: childNodes))</sup>"
            case .link:
                return renderLink(node, childNodes: childNodes)
            case .wikiLink:
                // `[[target|alias]]` links to the target and shows the alias.
                let label = renderInlineContent(in: node.wikiLinkLabelRange(in: document.text) ?? node.range, nodes: childNodes)
                let href = rawText(in: node.contentRange ?? node.range).trimmingCharacters(in: .whitespacesAndNewlines)
                return "<a class=\"wiki-link\" href=\"\(Self.escapeAttribute(href))\">\(label)</a>"
            case .image, .htmlImage:
                return renderImage(node)
            case .imageEmbed:
                return renderEmbeddedImage(node)
            case .htmlInline:
                return options.safeHTMLPolicy.sanitizeHTMLFragment(rawText(in: node.range))
            case .htmlEntity:
                return node.htmlEntityDecodedText(in: document.text).map(Self.escapeHTML) ?? Self.escapeHTML(rawText(in: node.range))
            case .htmlMedia:
                return renderHTMLMedia(node)
            case .emojiShortcode:
                return Self.escapeHTML(rawText(in: node.range))
            case .footnoteReference(let id):
                renderedFootnoteIDs.appendUnique(id)
                let escapedID = Self.escapeAttribute(id)
                return "<sup id=\"fnref-\(escapedID)\"><a href=\"#fn-\(escapedID)\">\(Self.escapeHTML(id))</a></sup>"
            case .latexInline:
                return renderLatexInline(node)
            default:
                return Self.escapeHTML(rawText(in: node.contentRange ?? node.range))
            }
        }

        private mutating func renderLink(_ node: MarkdownMarkupNode, childNodes: [MarkdownMarkupNode]) -> String {
            let label = renderInlineContent(in: node.contentRange ?? node.range, nodes: childNodes)
            let destination = node.markdownLinkDestination(in: document.text, markup: document.markup) ?? rawText(in: node.contentRange ?? node.range)
            let href = safeHref(destination)
            return "<a href=\"\(Self.escapeAttribute(href))\">\(label)</a>"
        }

        private mutating func renderLatexInline(_ node: MarkdownMarkupNode) -> String {
            let latex = rawText(in: node.contentRange ?? node.range).trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                if let html = try options.latexRenderer?.renderHTML(latex: latex, displayMode: false, theme: options.theme) {
                    return html
                }
            } catch {
                return "<code>\(Self.escapeHTML(latex))</code>"
            }
            return "<span class=\"math math-inline\">\(Self.escapeHTML(latex))</span>"
        }

        private mutating func renderImage(_ node: MarkdownMarkupNode) -> String {
            guard let request = node.markdownImageRequest(in: document.text, markup: document.markup)?.withDocumentURL(options.documentURL) else {
                return Self.escapeHTML(rawText(in: node.range))
            }
            let resolved = resolvedImageSource(for: request)
            let dimensions = imageDimensions(from: node)
            let title = request.title?.nonEmpty.map { " title=\"\(Self.escapeAttribute($0))\"" } ?? ""
            let width = dimensions.width.map { " width=\"\(Self.escapeAttribute($0))\"" } ?? ""
            let height = dimensions.height.map { " height=\"\(Self.escapeAttribute($0))\"" } ?? ""
            return "<img src=\"\(Self.escapeAttribute(resolved))\" alt=\"\(Self.escapeAttribute(request.altText))\"\(title)\(width)\(height)>"
        }

        private func resolvedImageSource(for request: MarkdownImageRequest) -> String {
            let preferredSource = request.preferredSource.trimmingCharacters(in: .whitespacesAndNewlines)
            if request.documentURL == nil,
               request.rootResolvedSource == nil,
               !preferredSource.hasPrefix("/"),
               !preferredSource.hasPrefix("~"),
               !Self.hasURLScheme(preferredSource) {
                return preferredSource
            }
            return options.imageResolver.resolveImagePath(MarkdownImagePathContext(request: request))?.source
                ?? request.resolvedSource
        }

        private func renderEmbeddedImage(_ node: MarkdownMarkupNode) -> String {
            let source = rawText(in: node.contentRange ?? node.range)
            return "<img src=\"\(Self.escapeAttribute(source))\" alt=\"\">"
        }

        private func renderHTMLMedia(_ node: MarkdownMarkupNode) -> String {
            guard let request = node.htmlMediaRequest(in: document.text) else {
                return Self.escapeHTML(rawText(in: node.range))
            }
            let title = request.title?.nonEmpty ?? request.kind.rawValue.uppercased()
            return """
            <figure class="html-media html-media-\(Self.escapeAttribute(request.kind.rawValue))" data-src="\(Self.escapeAttribute(request.source))"><figcaption>\(Self.escapeHTML(title)): \(Self.escapeHTML(request.source))</figcaption></figure>
            """
        }

        private func singleImageChild(in node: MarkdownMarkupNode) -> MarkdownMarkupNode? {
            let meaningfulChildren = node.children.filter {
                switch $0.kind {
                case .image, .htmlImage, .imageEmbed:
                    return true
                default:
                    return false
                }
            }
            guard meaningfulChildren.count == 1,
                  let image = meaningfulChildren.first,
                  let contentRange = node.contentRange else {
                return nil
            }
            let before = NSRange(location: contentRange.location, length: image.range.location - contentRange.location)
            let after = NSRange(location: NSMaxRange(image.range), length: NSMaxRange(contentRange) - NSMaxRange(image.range))
            return rawText(in: before).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && rawText(in: after).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? image : nil
        }

        private func imageDimensions(from node: MarkdownMarkupNode) -> (width: String?, height: String?) {
            let raw = rawText(in: node.range)
            let regex = try! NSRegularExpression(
                pattern: #"\s=([0-9]{1,5}(?:px|%)?)?x([0-9]{1,5}(?:px|%)?)?\s*\)?$"#,
                options: []
            )
            let nsRaw = raw as NSString
            guard let match = regex.firstMatch(in: raw, options: [], range: NSRange(location: 0, length: nsRaw.length)) else {
                return (nil, nil)
            }
            let width = match.range(at: 1).location == NSNotFound ? nil : nsRaw.substring(with: match.range(at: 1))
            let height = match.range(at: 2).location == NSNotFound ? nil : nsRaw.substring(with: match.range(at: 2))
            return (width, height)
        }

        private func safeHref(_ raw: String) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased().hasPrefix("javascript:") {
                return "#"
            }
            return trimmed
        }

        private func plainText(in range: NSRange) -> String {
            rawText(in: range).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private func rawText(in range: NSRange) -> String {
            guard range.location != NSNotFound,
                  range.location >= 0,
                  range.length >= 0,
                  NSMaxRange(range) <= nsText.length else {
                return ""
            }
            return nsText.substring(with: range)
        }

        private static func inlineOrder(_ lhs: MarkdownMarkupNode, _ rhs: MarkdownMarkupNode) -> Bool {
            lhs.range.location == rhs.range.location
                ? lhs.range.length > rhs.range.length
                : lhs.range.location < rhs.range.location
        }

        private static func contains(_ child: NSRange, in parent: NSRange) -> Bool {
            child.location >= parent.location && NSMaxRange(child) <= NSMaxRange(parent)
        }

        private static func rangeKey(_ range: NSRange) -> String {
            "\(range.location):\(range.length)"
        }

        private static func hasURLScheme(_ source: String) -> Bool {
            source.range(
                of: #"^[A-Za-z][A-Za-z0-9+.-]*:"#,
                options: .regularExpression
            ) != nil
        }

        private static func escapeHTML(_ value: String) -> String {
            MarkdownHTMLRenderer.escapeHTML(value)
        }

        private static func escapeAttribute(_ value: String) -> String {
            MarkdownHTMLRenderer.escapeAttribute(value)
        }
    }
}

private extension MarkdownTableAlignment {
    var htmlAttribute: String {
        switch self {
        case .none:
            return ""
        case .left:
            return " style=\"text-align: left\""
        case .center:
            return " style=\"text-align: center\""
        case .right:
            return " style=\"text-align: right\""
        }
    }
}

private extension MarkdownDiagramKind {
    var cssClass: String {
        switch self {
        case .mermaid:
            return "mermaid"
        case .flowchart:
            return "flowchart"
        case .sequence:
            return "sequence"
        case .custom(let value):
            return value
        }
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}

private extension Array where Element == String {
    mutating func appendUnique(_ value: String) {
        if !contains(value) {
            append(value)
        }
    }
}
