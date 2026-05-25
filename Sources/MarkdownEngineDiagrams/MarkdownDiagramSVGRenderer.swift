//
//  MarkdownDiagramSVGRenderer.swift
//  MarkdownEngineDiagrams
//
//  Export-oriented SVG renderer for Mermaid plus legacy diagram fences.
//

import Foundation
import JavaScriptCore
import MarkdownEngineCore

public struct MarkdownDiagramWebSVGRenderer: DiagramRenderer {
    public var mermaidTimeout: TimeInterval

    public init(mermaidTimeout: TimeInterval = 5) {
        self.mermaidTimeout = mermaidTimeout
    }

    public func renderSVG(request: MermaidDiagramRequest, theme: MarkdownHTMLRenderTheme) throws -> String {
        switch request.kind {
        case .mermaid, .custom:
            return try MermaidWebRenderer.renderSynchronously(
                source: request.source,
                theme: MermaidRenderTheme(htmlTheme: theme),
                scale: 2,
                timeout: mermaidTimeout
            ).svg
        case .flowchart:
            return try LegacyDiagramJavaScriptRenderer.renderSVG(kind: .flowchart, source: request.source, theme: theme)
        case .sequence:
            return try LegacyDiagramJavaScriptRenderer.renderSVG(kind: .sequence, source: request.source, theme: theme)
        }
    }
}

public struct MarkdownDiagramSVGRenderer: DiagramRenderer {
    private let renderer: MarkdownDiagramWebSVGRenderer

    public init(mermaidTimeout: TimeInterval = 5) {
        self.renderer = MarkdownDiagramWebSVGRenderer(mermaidTimeout: mermaidTimeout)
    }

    public func renderSVG(request: MermaidDiagramRequest, theme: MarkdownHTMLRenderTheme) throws -> String {
        try renderer.renderSVG(request: request, theme: theme)
    }
}

private enum LegacyDiagramJavaScriptRenderer {
    static func renderSVG(kind: MarkdownDiagramKind, source: String, theme: MarkdownHTMLRenderTheme) throws -> String {
        guard let scriptURL = Bundle.module.url(
            forResource: "legacy-diagram-renderer",
            withExtension: "js",
            subdirectory: "LegacyDiagramRenderer"
        ) ?? Bundle.module.url(
            forResource: "legacy-diagram-renderer",
            withExtension: "js"
        ) else {
            throw LegacyDiagramRenderError.missingResources
        }
        let script = try String(contentsOf: scriptURL, encoding: .utf8)
        guard let context = JSContext() else {
            throw LegacyDiagramRenderError.rendererUnavailable
        }
        var exceptionMessage: String?
        context.exceptionHandler = { _, exception in
            exceptionMessage = exception?.toString()
        }
        context.evaluateScript(script)
        if let exceptionMessage {
            throw LegacyDiagramRenderError.rendererFailed(exceptionMessage)
        }
        let renderer = context.objectForKeyedSubscript("renderLegacyDiagram")
        let kindName: String
        switch kind {
        case .flowchart:
            kindName = "flowchart"
        case .sequence:
            kindName = "sequence"
        case .mermaid:
            kindName = "mermaid"
        case .custom(let value):
            kindName = value
        }
        guard let result = renderer?.call(withArguments: [kindName, source, theme.rawValue]) else {
            throw LegacyDiagramRenderError.unexpectedResult
        }
        if let exceptionMessage {
            throw LegacyDiagramRenderError.rendererFailed(exceptionMessage)
        }
        guard let svg = result.toString(), svg.contains("<svg") else {
            throw LegacyDiagramRenderError.unexpectedResult
        }
        return svg
    }
}

private enum LegacyDiagramRenderError: LocalizedError {
    case missingResources
    case rendererUnavailable
    case unexpectedResult
    case rendererFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingResources:
            return "Bundled legacy diagram renderer resources are missing."
        case .rendererUnavailable:
            return "The legacy diagram JavaScript renderer is unavailable."
        case .unexpectedResult:
            return "The legacy diagram renderer returned an unexpected result."
        case .rendererFailed(let message):
            return message
        }
    }
}

private enum LegacyFlowchartSVGRenderer {
    struct Node {
        let id: String
        let label: String
    }

    static func render(source: String, theme: MarkdownHTMLRenderTheme) -> String {
        let nodes = parseNodes(source)
        let edges = parseEdges(source)
        let orderedNodes = ordered(nodes: nodes, edges: edges)
        let width = 520
        let height = max(160, 70 + orderedNodes.count * 92)
        let colors = DiagramPalette(theme: theme)

        var svg = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(width) \(height)" role="graphics-document document" aria-roledescription="flowchart">
        <defs><marker id="arrow-flow" markerWidth="10" markerHeight="8" refX="9" refY="4" orient="auto"><path d="M0,0 L10,4 L0,8 Z" fill="\(colors.stroke)"/></marker></defs>
        <rect x="0" y="0" width="\(width)" height="\(height)" rx="14" fill="\(colors.background)"/>
        """

        let x = 130
        let yStart = 34
        let boxWidth = 260
        let boxHeight = 54
        var positions: [String: (x: Int, y: Int)] = [:]

        for (index, node) in orderedNodes.enumerated() {
            let y = yStart + index * 92
            positions[node.id] = (x, y)
            svg += """
            <rect x="\(x)" y="\(y)" width="\(boxWidth)" height="\(boxHeight)" rx="10" fill="\(colors.nodeFill)" stroke="\(colors.stroke)" stroke-width="1.5"/>
            <text x="\(x + boxWidth / 2)" y="\(y + 34)" text-anchor="middle" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="15" fill="\(colors.text)">\(escape(node.label))</text>
            """
        }

        for edge in edges {
            guard let from = positions[edge.from],
                  let to = positions[edge.to] else { continue }
            let startX = from.x + boxWidth / 2
            let startY = from.y + boxHeight
            let endX = to.x + boxWidth / 2
            let endY = to.y
            svg += """
            <path d="M\(startX),\(startY) C\(startX),\(startY + 28) \(endX),\(endY - 28) \(endX),\(endY)" fill="none" stroke="\(colors.stroke)" stroke-width="1.5" marker-end="url(#arrow-flow)"/>
            """
        }

        svg += "</svg>"
        return svg
    }

    private static func parseNodes(_ source: String) -> [String: Node] {
        var nodes: [String: Node] = [:]
        let regex = try! NSRegularExpression(pattern: #"^\s*([A-Za-z0-9_]+)\s*=>\s*[A-Za-z0-9_]+(?:\([^)]*\))?\s*:\s*(.+)$"#)
        for line in source.components(separatedBy: .newlines) {
            let nsLine = line as NSString
            guard let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) else {
                continue
            }
            let id = nsLine.substring(with: match.range(at: 1))
            let label = nsLine.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            nodes[id] = Node(id: id, label: label.isEmpty ? id : label)
        }
        return nodes
    }

    private static func parseEdges(_ source: String) -> [(from: String, to: String)] {
        let regex = try! NSRegularExpression(pattern: #"([A-Za-z0-9_]+)(?:\([^)]*\))?\s*->\s*([A-Za-z0-9_]+)"#)
        var edges: [(from: String, to: String)] = []
        for line in source.components(separatedBy: .newlines) where line.contains("->") {
            let nsLine = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            for match in matches {
                edges.append((nsLine.substring(with: match.range(at: 1)), nsLine.substring(with: match.range(at: 2))))
            }
        }
        return edges
    }

    private static func ordered(nodes: [String: Node], edges: [(from: String, to: String)]) -> [Node] {
        var ids: [String] = []
        for edge in edges {
            if !ids.contains(edge.from) { ids.append(edge.from) }
            if !ids.contains(edge.to) { ids.append(edge.to) }
        }
        for id in nodes.keys.sorted() where !ids.contains(id) {
            ids.append(id)
        }
        return ids.map { nodes[$0] ?? Node(id: $0, label: $0) }
    }
}

private enum LegacySequenceSVGRenderer {
    static func render(source: String, theme: MarkdownHTMLRenderTheme) -> String {
        let messages = parseMessages(source)
        let participants = orderedParticipants(messages)
        let width = max(360, 120 + participants.count * 160)
        let height = max(180, 92 + messages.count * 72)
        let colors = DiagramPalette(theme: theme)

        var svg = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(width) \(height)" role="graphics-document document" aria-roledescription="sequence">
        <defs><marker id="arrow-sequence" markerWidth="10" markerHeight="8" refX="9" refY="4" orient="auto"><path d="M0,0 L10,4 L0,8 Z" fill="\(colors.stroke)"/></marker></defs>
        <rect x="0" y="0" width="\(width)" height="\(height)" rx="14" fill="\(colors.background)"/>
        """

        var xByParticipant: [String: Int] = [:]
        for (index, participant) in participants.enumerated() {
            let x = 80 + index * 160
            xByParticipant[participant] = x
            svg += """
            <rect x="\(x - 54)" y="24" width="108" height="34" rx="8" fill="\(colors.nodeFill)" stroke="\(colors.stroke)" stroke-width="1.2"/>
            <text x="\(x)" y="46" text-anchor="middle" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="13" fill="\(colors.text)">\(escape(participant))</text>
            <line x1="\(x)" y1="58" x2="\(x)" y2="\(height - 28)" stroke="\(colors.mutedStroke)" stroke-dasharray="5 5"/>
            """
        }

        for (index, message) in messages.enumerated() {
            guard let fromX = xByParticipant[message.from],
                  let toX = xByParticipant[message.to] else { continue }
            let y = 96 + index * 72
            let dash = message.dashed ? " stroke-dasharray=\"5 4\"" : ""
            svg += """
            <line x1="\(fromX)" y1="\(y)" x2="\(toX)" y2="\(y)" stroke="\(colors.stroke)" stroke-width="1.5"\(dash) marker-end="url(#arrow-sequence)"/>
            <text x="\((fromX + toX) / 2)" y="\(y - 10)" text-anchor="middle" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="13" fill="\(colors.text)">\(escape(message.label))</text>
            """
        }

        svg += "</svg>"
        return svg
    }

    private static func parseMessages(_ source: String) -> [(from: String, to: String, label: String, dashed: Bool)] {
        let regex = try! NSRegularExpression(pattern: #"^\s*([A-Za-z0-9_ .-]+?)\s*(-{1,2}>)\s*([A-Za-z0-9_ .-]+?)\s*:\s*(.+)$"#)
        return source.components(separatedBy: .newlines).compactMap { line in
            let nsLine = line as NSString
            guard let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) else {
                return nil
            }
            let arrow = nsLine.substring(with: match.range(at: 2))
            return (
                from: nsLine.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines),
                to: nsLine.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespacesAndNewlines),
                label: nsLine.substring(with: match.range(at: 4)).trimmingCharacters(in: .whitespacesAndNewlines),
                dashed: arrow == "-->"
            )
        }
    }

    private static func orderedParticipants(_ messages: [(from: String, to: String, label: String, dashed: Bool)]) -> [String] {
        var participants: [String] = []
        for message in messages {
            if !participants.contains(message.from) { participants.append(message.from) }
            if !participants.contains(message.to) { participants.append(message.to) }
        }
        return participants.isEmpty ? ["A", "B"] : participants
    }
}

private struct DiagramPalette {
    let background: String
    let nodeFill: String
    let text: String
    let stroke: String
    let mutedStroke: String

    init(theme: MarkdownHTMLRenderTheme) {
        switch theme {
        case .default:
            background = "#ffffff"
            nodeFill = "#f6f8fa"
            text = "#24292f"
            stroke = "#57606a"
            mutedStroke = "#8c959f"
        case .dark:
            background = "#0d1117"
            nodeFill = "#161b22"
            text = "#e6edf3"
            stroke = "#8b949e"
            mutedStroke = "#6e7681"
        }
    }
}

private extension MermaidRenderTheme {
    init(htmlTheme: MarkdownHTMLRenderTheme) {
        switch htmlTheme {
        case .default:
            self = .default
        case .dark:
            self = .dark
        }
    }
}

private func escape(_ value: String) -> String {
    MarkdownHTMLRenderer.escapeHTML(value)
}
