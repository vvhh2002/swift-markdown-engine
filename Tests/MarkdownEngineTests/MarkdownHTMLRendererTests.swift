import Foundation
import MarkdownEngineCore
import MarkdownEngineDiagrams
import MarkdownEngineLatex
import Testing

@Suite("Markdown HTML renderer")
struct MarkdownHTMLRendererTests {
    @Test func astRendererExportsReferenceElements() throws {
        let markdown = """
        [TOC]

        # Title

        Paragraph with ==mark==, H~2~O, X^2^, <u>under</u>, and a footnote[^note].

        > [!NOTE] Callout **body**

        | Left | Center | Right |
        | :--- | :----: | ----: |
        | `a` | **b** | c |

        [========]

        ![Alt](image.png =120x80)

        [^note]: Footnote body
        """

        let html = MarkdownHTMLRenderer(
            markdown: markdown,
            options: MarkdownHTMLRenderOptions(latexRenderer: MarkdownHTMLLatexImageRenderer())
        ).renderBody()

        #expect(html.contains(#"<nav class="table-of-contents">"#))
        #expect(html.contains(#"<h1 id="title">Title</h1>"#))
        #expect(html.contains("<mark>mark</mark>"))
        #expect(html.contains("H<sub>2</sub>O"))
        #expect(html.contains("X<sup>2</sup>"))
        #expect(html.contains("<u>under</u>"))
        #expect(html.contains(#"<blockquote class="callout callout-note">"#))
        #expect(html.contains(#"<th style="text-align: left">Left</th>"#))
        #expect(html.contains(#"<th style="text-align: center">Center</th>"#))
        #expect(html.contains(#"<th style="text-align: right">Right</th>"#))
        #expect(html.contains(#"<div class="page-break""#))
        #expect(html.contains(#"<figure class="markdown-image markdown-image-single">"#))
        #expect(html.contains(#"width="120""#))
        #expect(html.contains(#"height="80""#))
        #expect(html.contains(#"<section class="footnotes">"#))
        #expect(html.contains("Footnote body"))
    }

    @Test func safeHTMLPolicyAllowsMarkdownEditorSubsetAndRejectsDangerousContent() {
        let markdown = """
        <span style="color: red; font-size: 14px; background-image: url(x)" onclick="bad()">Safe</span>
        <script>alert("x")</script>
        <a href="javascript:alert(1)">bad link</a>
        <ruby>漢<rt>han</rt></ruby>
        <kbd>⌘K</kbd>
        """

        let html = MarkdownHTMLRenderer(markdown: markdown).renderBody()

        #expect(html.contains(#"<span style="color: red; font-size: 14px">Safe</span>"#))
        #expect(!html.contains("onclick"))
        #expect(!html.contains("<script>"))
        #expect(html.contains("&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt;"))
        #expect(!html.contains("javascript:alert"))
        #expect(html.contains("<ruby>"))
        #expect(html.contains("<rt>han</rt>"))
        #expect(html.contains("<kbd>"))
    }

    @Test func safeHTMLPolicyBalancesTagsAndRejectsMismatchedClosers() {
        let markdown = """
        <details open><summary>More</summary><span style="color: blue">Body</details></span>
        """

        let html = MarkdownHTMLRenderer(markdown: markdown).renderBody()

        #expect(html.contains("<details open><summary>More</summary><span style=\"color: blue\">Body</span></details>"))
        #expect(!html.contains("</span></details></span>"))
    }

    @Test func astRendererExportsLinksAndInlineImages() {
        let html = MarkdownHTMLRenderer(
            markdown: "A [link](https://example.com) and an image ![alt](image.png)."
        ).renderBody()

        #expect(html.contains(#"<a href="https://example.com">link</a>"#), "\(html)")
        #expect(html.contains(#"<img src="image.png" alt="alt">"#), "\(html)")
    }

    @Test func astRendererExportsEscapedCharactersAndComplexLinkText() {
        let html = MarkdownHTMLRenderer(
            markdown: ##"5 \* 3 \[not a link\](x) \`not code\` \\ \& \#"##
        ).renderBody()

        #expect(html.contains("<p>5 * 3 [not a link](x) `not code` \\ &amp; #</p>"), "\(html)")
        #expect(!html.contains("<a "), "\(html)")
        #expect(!html.contains("<code>"), "\(html)")

        let links = MarkdownHTMLRenderer(
            markdown: "[link with `code`](https://example.com/a) [outer [inner] text](https://example.com/b)"
        ).renderBody()

        #expect(links.contains(#"<a href="https://example.com/a">link with <code>code</code></a>"#), "\(links)")
        #expect(links.contains(#"<a href="https://example.com/b">outer [inner] text</a>"#), "\(links)")

        let parenthesized = MarkdownHTMLRenderer(
            markdown: "[wiki](https://en.wikipedia.org/wiki/URL_(disambiguation))"
        ).renderBody()

        #expect(parenthesized.contains(#"<a href="https://en.wikipedia.org/wiki/URL_(disambiguation)">wiki</a>"#), "\(parenthesized)")
    }

    @Test func legacyDiagramRendererExportsFlowAndSequenceSVG() throws {
        let renderer = MarkdownDiagramWebSVGRenderer()
        let flow = try renderer.renderSVG(
            request: MermaidDiagramRequest(source: "st=>start: Start\nop=>operation: Work\nst->op", language: "flow"),
            theme: .default
        )
        let sequence = try renderer.renderSVG(
            request: MermaidDiagramRequest(source: "Alice->Bob: Hello\nBob-->Alice: OK", language: "sequence"),
            theme: .default
        )

        #expect(flow.contains("<svg"))
        #expect(flow.contains("Start"))
        #expect(flow.contains("Work"))
        #expect(sequence.contains("<svg"))
        #expect(sequence.contains("Alice"))
        #expect(sequence.contains("Hello"))
    }

    @Test func diagramRendererFailureFallsBackToFencedCode() {
        let markdown = """
        ```mermaid
        graph TD
          A --> B
        ```
        """
        let html = MarkdownHTMLRenderer(
            markdown: markdown,
            options: MarkdownHTMLRenderOptions(diagramRenderer: ThrowingDiagramRenderer())
        ).renderBody()

        #expect(html.contains(#"<pre><code class="language-mermaid">"#))
        #expect(html.contains("A --&gt; B"))
    }

    @Test func latexRendererExportsInlineAndBlockMathAsImages() {
        let markdown = """
        Inline $x^2$.

        $$a + b$$
        """
        let html = MarkdownHTMLRenderer(
            markdown: markdown,
            options: MarkdownHTMLRenderOptions(latexRenderer: MarkdownHTMLLatexImageRenderer())
        ).renderBody()

        #expect(html.contains(#"class="math math-inline""#), "\(html)")
        #expect(html.contains(#"class="math math-block""#), "\(html)")
        #expect(html.contains("data:image/png;base64,"), "\(html)")
    }

    @Test func htmlMediaExportsSafeMetadataPlaceholders() {
        let html = MarkdownHTMLRenderer(markdown: """
        Audio <audio src="sound.mp3" title="Sound"></audio>
        Video <video src="clip.mp4"></video>
        Frame <iframe src="embed.html" title="Embed"></iframe>
        """).renderBody()

        #expect(html.contains(#"class="html-media html-media-audio""#), "\(html)")
        #expect(html.contains(#"data-src="sound.mp3""#), "\(html)")
        #expect(html.contains(#"class="html-media html-media-video""#), "\(html)")
        #expect(html.contains(#"class="html-media html-media-iframe""#), "\(html)")
    }
}

private struct ThrowingDiagramRenderer: DiagramRenderer {
    func renderSVG(request: MermaidDiagramRequest, theme: MarkdownHTMLRenderTheme) throws -> String {
        throw NSError(domain: "MarkdownHTMLRendererTests", code: 1)
    }
}
