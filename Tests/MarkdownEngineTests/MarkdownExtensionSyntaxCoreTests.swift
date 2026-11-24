import Foundation
import Testing
import MarkdownEngineCore

@Suite("Markdown Extension Syntax")
struct MarkdownExtensionSyntaxCoreTests {
    @Test func tokenizerParsesYamlFrontMatterAndDoesNotConfuseThematicBreak() throws {
        let text = """
        ---
        title: Markdown sample
        image-root-url: assets
        ---

        # Body

        ---
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let frontMatter = try #require(tokens.first { $0.kind == .yamlFrontMatter })
        let rules = tokens.filter { $0.kind == .horizontalRule }
        let nsText = text as NSString

        #expect(nsText.substring(with: frontMatter.contentRange).contains("image-root-url"))
        #expect(frontMatter.markerRanges.count == 2)
        #expect(rules.count == 1)

        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        #expect(!state.display.contains("image-root-url"))
        #expect(state.display.contains("Body"))
    }

    @Test func frontMatterParsesImageMetadataKeysAndAnnotatesImageRequests() throws {
        let text = """
        ---
        title: Markdown sample
        image-root-url: /Users/Abner/Website/static-assets/
        image-copy-destination: "_media"
        ---

        ![Alt](/blog/img/test.png)
        ![Remote](https://example.com/image.png)
        """
        let document = MarkdownParsedDocument.parse(text)
        let frontMatter = try #require(document.frontMatter)
        let modelFrontMatter = try #require(document.model.frontMatter)
        let images = document.tokens.filter { $0.kind == .image }
        let rootImage = try #require(images.first)
        let remoteImage = try #require(images.last)
        let rootRequest = try #require(MarkdownTokenizer.markdownImageRequest(
            from: rootImage,
            in: text,
            tokens: document.tokens,
            document: document
        ))
        let remoteRequest = try #require(MarkdownTokenizer.markdownImageRequest(
            from: remoteImage,
            in: text,
            tokens: document.tokens,
            document: document
        ))

        #expect(frontMatter == modelFrontMatter)
        #expect(frontMatter["title"] == "Markdown sample")
        #expect(frontMatter.imageRootURL == "/Users/Abner/Website/static-assets/")
        #expect(frontMatter.imageCopyDestination == "_media")
        #expect(rootRequest.source == "/blog/img/test.png")
        #expect(rootRequest.imageRootURL == "/Users/Abner/Website/static-assets/")
        #expect(rootRequest.imageCopyDestination == "_media")
        #expect(rootRequest.rootResolvedSource == "file:///Users/Abner/Website/static-assets/blog/img/test.png")
        #expect(rootRequest.preferredSource == rootRequest.rootResolvedSource)
        #expect(remoteRequest.rootResolvedSource == nil)
        #expect(remoteRequest.preferredSource == "https://example.com/image.png")
        #expect(MarkdownImageRequest.sourceByApplyingImageRootURL(
            source: "/blog/img/test.png",
            rootURL: "https://static.example.com/assets"
        ) == "https://static.example.com/assets/blog/img/test.png")
    }

    @Test func legacyImageMetadataKeysAreIgnored() {
        let legacyRootKey = ["ty", "pora-root-url"].joined()
        let legacyCopyKey = ["ty", "pora-copy-images-to"].joined()
        let frontMatter = MarkdownFrontMatter(values: [
            legacyRootKey: "https://static.example.com/assets",
            legacyCopyKey: "media"
        ])
        let request = MarkdownImageRequest(
            altText: "Legacy",
            source: "/blog/img/test.png",
            frontMatter: frontMatter
        )

        #expect(frontMatter.imageRootURL == nil)
        #expect(frontMatter.imageCopyDestination == nil)
        #expect(request.rootResolvedSource == nil)
        #expect(request.preferredSource == "/blog/img/test.png")
    }

    @Test func htmlImageTagsProduceMarkdownImageRequests() throws {
        let text = """
        ---
        image-root-url: https://static.example.com/assets
        ---

        <img src="/blog/img/test.png" alt="Poster" title="Poster Title" style="zoom:50%" />

        `<img src="ignored.png">`
        """
        let document = MarkdownParsedDocument.parse(text)
        let imageToken = try #require(document.tokens.first { $0.kind == .image })
        let request = try #require(MarkdownTokenizer.markdownImageRequest(
            from: imageToken,
            in: text,
            tokens: document.tokens,
            document: document
        ))
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let imageAtoms = state.segments.compactMap { segment -> MarkdownImageRequest? in
            if case .atom(.markdownImage(let request)) = segment.kind { return request }
            return nil
        }
        let imageStyles = MarkdownStylePlanner.makePlan(text: text, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)).flatMap(\.styles).compactMap { style -> MarkdownImageRequest? in
            if case .imageAttachment(.markdownImage(let request)) = style { return request }
            return nil
        }

        #expect(document.tokens.filter { $0.kind == .image }.count == 1)
        #expect(request.altText == "Poster")
        #expect(request.source == "/blog/img/test.png")
        #expect(request.title == "Poster Title")
        #expect(request.rootResolvedSource == "https://static.example.com/assets/blog/img/test.png")
        #expect(imageAtoms == [request])
        #expect(imageStyles == [request])
        #expect(!state.display.contains(#"<img src="/blog/img/test.png""#))
        #expect(state.display.contains(#"<img src="ignored.png">"#))
    }

    @Test func standaloneImageParagraphsReceiveCenteredImageBlockStyle() {
        let standalonePlans = MarkdownStylePlanner.makePlan(text: "![Alt](image.png)", configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let inlinePlans = MarkdownStylePlanner.makePlan(text: "Before ![Alt](image.png) after", configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))

        #expect(standalonePlans.contains { $0.styles.contains(.paragraph(.imageBlock)) })
        #expect(!inlinePlans.contains { $0.styles.contains(.paragraph(.imageBlock)) })
    }

    @Test func mediaHtmlTagsProduceSafePlaceholderSegments() throws {
        let text = """
        <audio src="sound.mp3" title="Sound"></audio>
        <video src="movie.mp4" title="Demo"></video>
        <iframe src="https://example.com/embed"></iframe>

        `<iframe src="ignored"></iframe>`
        """
        let document = MarkdownParsedDocument.parse(text)
        let mediaTokens = document.tokens.filter { $0.kind == .htmlMedia }
        let mediaNodes = document.markup.descendants().filter {
            if case .htmlMedia = $0.kind { return true }
            return false
        }
        let requests = try mediaNodes.map { node in
            try #require(node.htmlMediaRequest(in: text))
        }
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let mediaAtoms = state.segments.compactMap { segment -> MarkdownHTMLMediaRequest? in
            if case .atom(.htmlMedia(let request)) = segment.kind { return request }
            return nil
        }
        let mediaStyles = MarkdownStylePlanner.makePlan(text: text, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg)).flatMap(\.styles).compactMap { style -> MarkdownHTMLMediaRequest? in
            if case .imageAttachment(.htmlMedia(let request)) = style { return request }
            return nil
        }

        #expect(mediaTokens.count == 3)
        #expect(requests == [
            MarkdownHTMLMediaRequest(kind: .audio, source: "sound.mp3", title: "Sound"),
            MarkdownHTMLMediaRequest(kind: .video, source: "movie.mp4", title: "Demo"),
            MarkdownHTMLMediaRequest(kind: .iframe, source: "https://example.com/embed")
        ])
        #expect(mediaAtoms == requests)
        #expect(mediaStyles == requests)
        #expect(!state.display.contains("<video"))
        #expect(!state.display.contains("<audio"))
        #expect(!state.display.contains("https://example.com/embed"))
        #expect(state.display.contains(#"<iframe src="ignored"></iframe>"#))
    }

    @Test func htmlInlineTagsProduceSemanticStylesWithoutChangingStorage() throws {
        let text = """
        Inline <abbr title="Hyper Text Markup Language">HTML</abbr> and <span style="color:red">red</span>.
        """
        let document = MarkdownParsedDocument.parse(text)
        let htmlInlineNodes = document.markup.descendants().filter {
            if case .htmlInline = $0.kind { return true }
            return false
        }
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let plans = MarkdownStylePlanner.makePlan(text: text, tokens: document.tokens, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let nsText = text as NSString
        let abbr = try #require(htmlInlineNodes.first {
            if case .htmlInline(let tagName) = $0.kind { return tagName == "abbr" }
            return false
        })
        let span = try #require(htmlInlineNodes.first {
            if case .htmlInline(let tagName) = $0.kind { return tagName == "span" }
            return false
        })

        #expect(document.tokens.filter { $0.kind == .htmlInline }.count == 2)
        #expect(nsText.substring(with: abbr.contentRange ?? NSRange(location: 0, length: 0)) == "HTML")
        #expect(nsText.substring(with: span.contentRange ?? NSRange(location: 0, length: 0)) == "red")
        #expect(state.storage == text)
        #expect(state.display.contains("Inline HTML and red."))
        #expect(!state.display.contains("<abbr"))
        #expect(!state.display.contains("</span>"))
        #expect(plans.contains { $0.range == abbr.contentRange && $0.styles.contains(.abbreviation) })
        #expect(plans.contains { $0.range == abbr.range && $0.styles.contains(.spellingSuppressed) })
    }

    @Test func htmlBlockNodesPreserveSourceAndRangeIdentity() throws {
        let rawHTML = """
        <div class="note">
        <span style="color:red">red</span>
        </div>
        """
        let text = """
        Before

        \(rawHTML)

        After
        """
        let document = MarkdownParsedDocument.parse(text)
        let htmlBlock = try #require(document.markup.descendants().first { $0.kind == .htmlBlock })
        let modelBlock = try #require(document.model.flattenedBlocks.first { $0.kind == .htmlBlock })
        let htmlBlockTokenIndex = try #require(document.tokens.firstIndex { $0.kind == .htmlBlock })
        let nsText = text as NSString
        let expectedRange = nsText.range(of: rawHTML)
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: [htmlBlockTokenIndex]
        )

        #expect(document.tokens.filter { $0.kind == .htmlBlock }.count == 1)
        #expect(htmlBlock.range == expectedRange)
        #expect(htmlBlock.contentRange == expectedRange)
        #expect(modelBlock.range == expectedRange)
        #expect(nsText.substring(with: htmlBlock.range) == rawHTML)
        #expect(activeState.display.contains(#"<span style="color:red">red</span>"#))
    }

    @Test func rawHTMLTagAttributesDoNotCreateMarkdownLinksOrMedia() throws {
        let text = """
        <script src="https://example.com/app.js"></script>

        Inline <span title="[Ref](https://example.com)" data-mail="user@example.com" data-image="![Alt](sample.png)">raw</span>.
        """
        let document = MarkdownParsedDocument.parse(text)
        let nsText = text as NSString
        let scriptRange = nsText.range(of: #"<script src="https://example.com/app.js"></script>"#)
        let spanOpeningRange = nsText.range(of: #"<span title="[Ref](https://example.com)" data-mail="user@example.com" data-image="![Alt](sample.png)">"#)
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)

        #expect(document.tokens.contains { $0.kind == .htmlBlock && $0.range == scriptRange })
        #expect(!document.tokens.contains {
            $0.kind == .link && NSIntersectionRange($0.range, scriptRange).length > 0
        })
        #expect(!document.tokens.contains {
            $0.kind == .link && NSIntersectionRange($0.range, spanOpeningRange).length > 0
        })
        #expect(!document.tokens.contains {
            $0.kind == .image && NSIntersectionRange($0.range, spanOpeningRange).length > 0
        })
        #expect(!document.tokens.contains { $0.kind == .htmlMedia })
        #expect(state.display.contains(#"<script src="https://example.com/app.js"></script>"#))
        #expect(state.display.contains("Inline raw."))
    }

    @Test func htmlLineBreakTagsProjectToWysiwygLineBreaks() throws {
        let text = "Line<br/>Break and Line 2<br />Break 2"
        let document = MarkdownParsedDocument.parse(text)
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let brNodes = document.markup.descendants().filter {
            if case .htmlInline(let tagName) = $0.kind { return tagName == "br" }
            return false
        }

        #expect(brNodes.count == 2)
        #expect(state.display == "Line\nBreak and Line 2\nBreak 2")
    }

    @Test func tokenizerParsesSetextHeadingsFromSamples() throws {
        let text = """
        Heading 1
        =========

        Heading 2
        ---------
        """
        let document = MarkdownParsedDocument.parse(text)
        let headings = document.markup.descendants().filter {
            if case .heading = $0.kind { return true }
            return false
        }
        let tokens = document.tokens.filter { $0.kind == .heading }
        let nsText = text as NSString

        #expect(tokens.count == 2)
        #expect(headings.map(\.kind) == [.heading(level: 1), .heading(level: 2)])
        #expect(nsText.substring(with: tokens[0].contentRange) == "Heading 1")
        #expect(nsText.substring(with: tokens[1].contentRange) == "Heading 2")

        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        #expect(state.display.contains("Heading 1"))
        #expect(state.display.contains("Heading 2"))
        #expect(!state.display.contains("========="))
        #expect(!state.display.contains("---------"))
    }

    @Test func tokenizerParsesTocMarkersAndPageBreakMarkers() throws {
        let text = """
        [TOC]

        [========]
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)
        let toc = try #require(tokens.first { $0.kind == .tocMarker })
        let pageBreak = try #require(tokens.first { $0.kind == .pageBreak })
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let atomRoles = state.segments.compactMap { segment -> MarkdownDisplayAtomRole? in
            if case .atom(let role) = segment.kind { return role }
            return nil
        }
        let tocRequests = state.segments.compactMap { segment -> MarkdownTOCRequest? in
            if case .atom(.tableOfContents(let request)) = segment.kind { return request }
            return nil
        }

        #expect(toc.markerRanges.count == 1)
        #expect(pageBreak.markerRanges.count == 1)
        #expect(state.display.contains(MarkdownDisplayService.objectReplacementCharacter))
        #expect(tocRequests.count == 1)
        #expect(tocRequests.first?.items.isEmpty == true)
        #expect(atomRoles.contains(.pageBreak))
    }

    @Test func tokenizerParsesGithubAlertCallouts() throws {
        let text = """
        > [!NOTE] Helpful **note**
        > [!WARNING]
        > Be careful

        ```markdown
        > [!TIP] ignored
        ```
        """
        let document = MarkdownParsedDocument.parse(text)
        let tokens = document.tokens.filter { $0.kind == .callout }
        let callouts = document.markup.descendants().filter {
            if case .callout = $0.kind { return true }
            return false
        }
        let modelCallouts = document.model.flattenedBlocks.filter {
            if case .callout = $0.kind { return true }
            return false
        }
        let nsText = text as NSString
        let note = try #require(callouts.first { $0.kind == .callout(kind: .note, level: 1) })
        let warning = try #require(callouts.first { $0.kind == .callout(kind: .warning, level: 1) })
        let warningBody = try #require(callouts.first {
            $0.kind == .callout(kind: .warning, level: 1)
                && (text as NSString).substring(with: $0.contentRange ?? NSRange(location: 0, length: 0)) == "Be careful"
        })
        let plans = MarkdownStylePlanner.makePlan(text: text, tokens: document.tokens, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)

        #expect(tokens.count == 3)
        #expect(callouts.count == 3)
        #expect(modelCallouts.map(\.kind) == [
            .callout(kind: .note, level: 1),
            .callout(kind: .warning, level: 1),
            .callout(kind: .warning, level: 1)
        ])
        #expect(nsText.substring(with: note.contentRange ?? NSRange(location: 0, length: 0)) == "Helpful **note**")
        #expect(nsText.substring(with: warning.contentRange ?? NSRange(location: 0, length: 0)) == "")
        #expect(nsText.substring(with: warningBody.markerRanges[0]) == "> ")
        #expect(note.markerRanges.count == 2)
        #expect(nsText.substring(with: note.markerRanges[0]) == "> ")
        #expect(nsText.substring(with: note.markerRanges[1]) == "[!NOTE] ")
        #expect(note.children.contains { $0.kind == .strong })
        #expect(!state.display.contains("[!NOTE]"))
        #expect(!state.display.contains("[!WARNING]"))
        #expect(state.display.contains("Helpful note"))
        #expect(state.display.contains("> [!TIP] ignored"))
        #expect(plans.contains {
            $0.styles.contains(.paragraph(.callout(kind: .note, level: 1)))
        })
        #expect(plans.contains {
            $0.styles.contains(.paragraph(.callout(kind: .warning, level: 1)))
        })
    }

    @Test func outlineBuildsStableSlugsForAsciiUnicodeAndRepeatedHeadings() throws {
        let text = """
        # Intro Title!

        ## 你好 世界

        Intro Again
        -----------

        # Intro Title
        """
        let model = MarkdownDocumentModel.build(from: text)
        let outline = model.outline
        let nsText = text as NSString
        let first = try #require(outline.items.first)

        #expect(outline.items.map(\.level) == [1, 2, 2, 1])
        #expect(outline.items.map(\.title) == [
            "Intro Title!",
            "你好 世界",
            "Intro Again",
            "Intro Title"
        ])
        #expect(outline.items.map(\.slug) == [
            "intro-title",
            "你好-世界",
            "intro-again",
            "intro-title-1"
        ])
        #expect(nsText.substring(with: first.contentRange) == "Intro Title!")
        #expect(first.sourceRange.nsRange == first.storageRange)
    }

    @Test func internalHeadingLinksResolveToOutlineTargets() throws {
        let text = """
        # Intro Title

        See [Intro](#intro-title), [Intro Again](#intro-title-1), and [Unicode](#%E4%BD%A0%E5%A5%BD-%E4%B8%96%E7%95%8C).

        # Intro Title

        ## 你好 世界
        """
        let document = MarkdownParsedDocument.parse(text)
        let outline = document.model.outline
        let links = document.markup.descendants().filter { $0.kind == .link }
        let destinations = links.compactMap {
            $0.markdownLinkDestination(in: text, markup: document.markup)
        }
        let linkURLs = links.compactMap {
            $0.markdownLinkURL(in: text, markup: document.markup)
        }

        #expect(destinations == [
            "#intro-title",
            "#intro-title-1",
            "#%E4%BD%A0%E5%A5%BD-%E4%B8%96%E7%95%8C"
        ])
        #expect(linkURLs.compactMap(MarkdownInternalLinkTarget.destination(from:)) == [
            "#intro-title",
            "#intro-title-1",
            "#你好-世界"
        ])
        #expect(outline.item(forInternalLinkDestination: destinations[0])?.title == "Intro Title")
        #expect(outline.item(forInternalLinkDestination: destinations[1])?.slug == "intro-title-1")
        #expect(outline.item(forInternalLinkDestination: destinations[2])?.title == "你好 世界")
        #expect(outline.item(forInternalURL: linkURLs[0])?.title == "Intro Title")
        #expect(outline.item(forInternalLinkDestination: "#missing") == nil)
    }

    @Test func tocMarkersExposeOutlineDataWithDisplayRanges() throws {
        let text = """
        [TOC]

        # **Intro** [Link](#details)

        ## Details
        """
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let outline = state.outline
        let nsDisplay = state.display as NSString
        let tocMarker = try #require(outline.tocMarkers.first)
        let firstHeading = try #require(outline.items.first)
        let tocDisplayRange = try #require(tocMarker.displayRange)
        let headingDisplayRange = try #require(firstHeading.displayRange)
        let tocSegment = try #require(state.segments.first {
            if case .atom(.tableOfContents) = $0.kind { return true }
            return false
        })
        let tocRequest = try #require({
            if case .atom(.tableOfContents(let request)) = tocSegment.kind { return request }
            return nil
        }())

        #expect(outline.items.map(\.slug) == ["intro-link", "details"])
        #expect(firstHeading.title == "Intro Link")
        #expect(nsDisplay.substring(with: tocDisplayRange) == MarkdownDisplayService.objectReplacementCharacter)
        #expect(nsDisplay.substring(with: headingDisplayRange) == "Intro Link")
        #expect(tocSegment.displayRange == tocDisplayRange)
        #expect(tocRequest.marker.storageRange == tocMarker.storageRange)
        #expect(tocRequest.identity.contains("\(tocMarker.storageRange.location):\(tocMarker.storageRange.length)"))
        #expect(tocRequest.fingerprint.contains("intro-link"))
        #expect(tocRequest.items.map(\.title) == ["Intro Link", "Details"])
        #expect(tocRequest.items.map(\.slug) == ["intro-link", "details"])
        #expect(outline.item(forInternalLinkDestination: "#details")?.title == "Details")
    }

    @Test func tocDisplayProjectionUpdatesAfterHeadingEdits() throws {
        let first = """
        [TOC]

        # Old Title
        """
        let updated = """
        [TOC]

        # New Title

        ## Details
        """
        let firstState = MarkdownDisplayService.makeDisplayState(from: first, mode: .wysiwyg)
        let updatedState = MarkdownDisplayService.makeDisplayState(from: updated, mode: .wysiwyg)
        let firstTOC = try #require(firstState.outline.tocMarkers.first?.displayRange)
        let updatedTOC = try #require(updatedState.outline.tocMarkers.first?.displayRange)
        let firstTOCRequest = try #require(firstState.segments.compactMap { segment -> MarkdownTOCRequest? in
            if case .atom(.tableOfContents(let request)) = segment.kind { return request }
            return nil
        }.first)
        let updatedTOCRequest = try #require(updatedState.segments.compactMap { segment -> MarkdownTOCRequest? in
            if case .atom(.tableOfContents(let request)) = segment.kind { return request }
            return nil
        }.first)

        #expect(firstState.outline.items.map(\.title) == ["Old Title"])
        #expect(updatedState.outline.items.map(\.title) == ["New Title", "Details"])
        #expect(firstTOCRequest.items.map(\.title) == ["Old Title"])
        #expect(updatedTOCRequest.items.map(\.title) == ["New Title", "Details"])
        #expect(firstTOCRequest.fingerprint != updatedTOCRequest.fingerprint)
        #expect((firstState.display as NSString).substring(with: firstTOC) == MarkdownDisplayService.objectReplacementCharacter)
        #expect((updatedState.display as NSString).substring(with: updatedTOC) == MarkdownDisplayService.objectReplacementCharacter)
    }


    @Test func tokenizerParsesReferenceLinksAndShortcutLinks() throws {
        let text = """
        [Reference][reference]
        [Collapsed][]
        [Shortcut]
        ![Image][image]

        [reference]: https://example.org/reference "Reference"
        [Collapsed]: https://example.com/collapsed
        [Shortcut]: https://example.com/shortcut
        [image]: https://example.com/image.png
        """
        let document = MarkdownParsedDocument.parse(text)
        let tokens = document.tokens.filter { $0.kind == .link }
        let images = document.tokens.filter { $0.kind == .image }
        let nsText = text as NSString
        let reference = try #require(tokens.first { $0.range == nsText.range(of: "[Reference][reference]") })
        let collapsed = try #require(tokens.first { $0.range == nsText.range(of: "[Collapsed][]") })
        let shortcut = try #require(tokens.first { $0.range == nsText.range(of: "[Shortcut]") })
        let referenceURL = try #require(URL(string: "https://example.org/reference"))
        let collapsedURL = try #require(URL(string: "https://example.com/collapsed"))
        let shortcutURL = try #require(URL(string: "https://example.com/shortcut"))
        let plans = MarkdownStylePlanner.makePlan(text: text, tokens: document.tokens, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))

        #expect(nsText.substring(with: reference.contentRange) == "Reference")
        #expect(nsText.substring(with: collapsed.contentRange) == "Collapsed")
        #expect(nsText.substring(with: shortcut.contentRange) == "Shortcut")
        #expect(reference.markerRanges.count == 4)
        #expect(collapsed.markerRanges.count == 4)
        #expect(shortcut.markerRanges.count == 2)
        #expect(images.count == 1)
        #expect(plans.contains { $0.range == reference.contentRange && $0.styles.contains(.link(referenceURL)) })
        #expect(plans.contains { $0.range == collapsed.contentRange && $0.styles.contains(.link(collapsedURL)) })
        #expect(plans.contains { $0.range == shortcut.contentRange && $0.styles.contains(.link(shortcutURL)) })
    }

    @Test func tokenizerParsesAutolinksBareUrlsAndEmails() throws {
        let text = """
        Visit <https://example.org/docs>, <support@example.com>, www.example.org/docs, https://example.com/path., and user@example.com.

        `https://ignored.example.com`
        """
        let document = MarkdownParsedDocument.parse(text)
        let tokens = document.tokens.filter { $0.kind == .link }
        let nsText = text as NSString
        let autolink = try #require(tokens.first { $0.range == nsText.range(of: "<https://example.org/docs>") })
        let emailAutolink = try #require(tokens.first { $0.range == nsText.range(of: "<support@example.com>") })
        let bareWWW = try #require(tokens.first { $0.range == nsText.range(of: "www.example.org/docs") })
        let bareURL = try #require(tokens.first { $0.range == nsText.range(of: "https://example.com/path") })
        let bareEmail = try #require(tokens.first { $0.range == nsText.range(of: "user@example.com") })
        let plans = MarkdownStylePlanner.makePlan(text: text, tokens: document.tokens, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let exampleDocsURL = try #require(URL(string: "https://example.org/docs"))
        let supportURL = try #require(URL(string: "mailto:support@example.com"))
        let wwwURL = try #require(URL(string: "https://www.example.org/docs"))
        let bareURLValue = try #require(URL(string: "https://example.com/path"))
        let userURL = try #require(URL(string: "mailto:user@example.com"))

        #expect(nsText.substring(with: autolink.contentRange) == "https://example.org/docs")
        #expect(nsText.substring(with: emailAutolink.contentRange) == "support@example.com")
        #expect(bareWWW.markerRanges.isEmpty)
        #expect(bareURL.markerRanges.isEmpty)
        #expect(bareEmail.markerRanges.isEmpty)
        #expect(!tokens.contains { $0.range == nsText.range(of: "https://ignored.example.com") })
        #expect(plans.contains { $0.range == autolink.contentRange && $0.styles.contains(.link(exampleDocsURL)) })
        #expect(plans.contains { $0.range == emailAutolink.contentRange && $0.styles.contains(.link(supportURL)) })
        #expect(plans.contains { $0.range == bareWWW.contentRange && $0.styles.contains(.link(wwwURL)) })
        #expect(plans.contains { $0.range == bareURL.contentRange && $0.styles.contains(.link(bareURLValue)) })
        #expect(plans.contains { $0.range == bareEmail.contentRange && $0.styles.contains(.link(userURL)) })
    }

    @Test func tokenizerParsesHighlightSubscriptSuperscriptExtensions() throws {
        let text = """
        ==highlight== H~2~O X^2^

        `==ignored== H~2~O X^2^`
        """
        let document = MarkdownParsedDocument.parse(text)
        let tokens = document.tokens
        let nsText = text as NSString
        let highlight = try #require(tokens.first { $0.kind == .highlight })
        let subscriptText = try #require(tokens.first { $0.kind == .subscriptText })
        let superscriptText = try #require(tokens.first { $0.kind == .superscriptText })
        let inlineCode = try #require(tokens.first { $0.kind == .inlineCode })
        let plans = MarkdownStylePlanner.makePlan(text: text, tokens: tokens, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)

        #expect(highlight.range == nsText.range(of: "==highlight=="))
        #expect(subscriptText.range == nsText.range(of: "~2~"))
        #expect(superscriptText.range == nsText.range(of: "^2^"))
        #expect(nsText.substring(with: highlight.contentRange) == "highlight")
        #expect(nsText.substring(with: subscriptText.contentRange) == "2")
        #expect(nsText.substring(with: superscriptText.contentRange) == "2")
        #expect(!tokens.contains {
            $0.kind == .highlight && NSIntersectionRange($0.range, inlineCode.range).length > 0
        })
        #expect(state.display.contains("highlight H2O X2"))
        #expect(!state.display.contains("==highlight=="))
        #expect(plans.contains { $0.range == highlight.contentRange && $0.styles.contains(.highlight) })
        #expect(plans.contains { $0.range == subscriptText.contentRange && $0.styles.contains(.subscriptText) })
        #expect(plans.contains { $0.range == superscriptText.contentRange && $0.styles.contains(.superscriptText) })
    }

    @Test func tokenizerParsesSafeHTMLInlineStyleTags() throws {
        let text = """
        <u class="sample">Underline</u> H<sub>2</sub>O X<sup>2</sup> <s>gone</s> <del>deleted</del> <mark>marked</mark>

        ` <u>ignored</u> <mark>ignored</mark> `
        """
        let document = MarkdownParsedDocument.parse(text)
        let tokens = document.tokens
        let nsText = text as NSString
        let underline = try #require(tokens.first { $0.kind == .underline })
        let subscriptText = try #require(tokens.first { $0.kind == .subscriptText })
        let superscriptText = try #require(tokens.first { $0.kind == .superscriptText })
        let strikeTokens = tokens.filter { $0.kind == .strikethrough }
        let highlight = try #require(tokens.first { $0.kind == .highlight })
        let inlineCode = try #require(tokens.first { $0.kind == .inlineCode })
        let plans = MarkdownStylePlanner.makePlan(text: text, tokens: tokens, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let renderedLine = state.display.components(separatedBy: "\n\n").first ?? state.display

        #expect(underline.range == nsText.range(of: #"<u class="sample">Underline</u>"#))
        #expect(nsText.substring(with: underline.contentRange) == "Underline")
        #expect(nsText.substring(with: subscriptText.contentRange) == "2")
        #expect(nsText.substring(with: superscriptText.contentRange) == "2")
        #expect(strikeTokens.count == 2)
        #expect(nsText.substring(with: highlight.contentRange) == "marked")
        #expect(!tokens.contains {
            $0.kind == .underline && NSIntersectionRange($0.range, inlineCode.range).length > 0
        })
        #expect(renderedLine.contains("Underline H2O X2 gone deleted marked"))
        #expect(!renderedLine.contains("<u"))
        #expect(!renderedLine.contains("</mark>"))
        #expect(plans.contains { $0.range == underline.contentRange && $0.styles.contains(.underline) })
        #expect(plans.contains { $0.range == subscriptText.contentRange && $0.styles.contains(.subscriptText) })
        #expect(plans.contains { $0.range == superscriptText.contentRange && $0.styles.contains(.superscriptText) })
        #expect(plans.contains { $0.range == highlight.contentRange && $0.styles.contains(.highlight) })
        #expect(strikeTokens.allSatisfy { token in
            plans.contains { $0.range == token.contentRange && $0.styles.contains(.strikethrough) }
        })
    }

    @Test func tokenizerParsesHtmlEntitiesForWysiwygDisplay() throws {
        let text = """
        Fish &amp; Chips &lt;tag&gt; &#169; &#xA9; &nbsp;

        `&amp;`
        """
        let document = MarkdownParsedDocument.parse(text)
        let tokens = document.tokens
        let nsText = text as NSString
        let entityTokens = tokens.filter { $0.kind == .htmlEntity }
        let inlineCode = try #require(tokens.first { $0.kind == .inlineCode })
        let ampIndex = try #require(tokens.firstIndex {
            $0.kind == .htmlEntity && $0.range == nsText.range(of: "&amp;")
        })
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let activeState = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            activeTokenIndices: [ampIndex]
        )

        #expect(entityTokens.count == 6)
        #expect(!entityTokens.contains { NSIntersectionRange($0.range, inlineCode.range).length > 0 })
        #expect(state.display.contains("Fish & Chips <tag> \u{00A9} \u{00A9} \u{00A0}"))
        #expect(!state.display.contains("&lt;tag&gt;"))
        #expect(activeState.display.contains("Fish &amp; Chips"))
    }

    @Test func tokenizerParsesEmojiShortcodesWithoutChangingDefaultDisplay() throws {
        let text = """
        Emoji :smile: :smiley: :star: :fa-star: :editormd-logo-5x:

        | :------------ |:---------------:| -----:|

        `:ignored:`
        <span title=":ignored:">raw</span>
        """
        let document = MarkdownParsedDocument.parse(text)
        let tokens = document.tokens.filter { $0.kind == .emojiShortcode }
        let nodes = document.markup.descendants().filter { $0.kind == .emojiShortcode }
        let modelEmojiNodes = document.model.flattenedInlineNodes.filter { $0.kind == .emojiShortcode }
        let inlineCode = try #require(document.tokens.first { $0.kind == .inlineCode })
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)

        #expect(tokens.map { (text as NSString).substring(with: $0.contentRange) } == [
            "smile", "smiley", "star", "fa-star", "editormd-logo-5x"
        ])
        #expect(nodes.compactMap { $0.emojiShortcode(in: text) } == [
            "smile", "smiley", "star", "fa-star", "editormd-logo-5x"
        ])
        #expect(modelEmojiNodes.count == 5)
        #expect(!tokens.contains { NSIntersectionRange($0.range, inlineCode.range).length > 0 })
        #expect(!tokens.contains { (text as NSString).substring(with: $0.range) == ":ignored:" })
        #expect(tokens.allSatisfy { $0.markerRanges.map(\.length) == [1, 1] })
        #expect(state.display.contains(":smile: :smiley: :star: :fa-star: :editormd-logo-5x:"))
    }

    @Test func emojiResolverMapsKnownShortcodesToGlyphs() throws {
        let resolver = StaticEmojiShortcodeResolver(mapping: [
            "smile": "\u{1F604}",
            "star": "\u{2B50}"
        ])

        #expect(resolver.emoji(for: "smile")?.replacement == "\u{1F604}")
        #expect(resolver.completions(matching: "s").map(\.shortcode) == ["smile", "star"])
        #expect(resolver.emoji(for: "missing") == nil)
    }

    @Test func emojiDisplayMappingPreservesStorageRanges() throws {
        let text = "Hello :smile:."
        let resolver = StaticEmojiShortcodeResolver(mapping: ["smile": "\u{1F604}"])
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            emojiResolver: resolver
        )
        let nsText = text as NSString
        let emojiStorageRange = nsText.range(of: ":smile:")
        let segment = try #require(state.segments.first {
            $0.storageRange == emojiStorageRange
        })

        #expect(state.display == "Hello \u{1F604}.")
        #expect(segment.displayRange.length == ("\u{1F604}" as NSString).length)
        #expect(state.storageRange(forDisplayRange: segment.displayRange) == emojiStorageRange)
    }

    @Test func emojiCompletionContextIncludesPartialShortcode() throws {
        let context = MarkdownCompletionContext.make(
            text: "Launch :smi",
            selectedRange: NSRange(location: 11, length: 0),
            partialWordRange: NSRange(location: 8, length: 3)
        )
        let resolver = StaticEmojiShortcodeResolver(mapping: ["smile": "\u{1F604}"])
        let provider = EmojiMarkdownCompletionProvider(resolver: resolver)

        #expect(context.kind == .emojiShortcode)
        #expect(context.partialWord == ":smi")
        #expect(context.partialWordRange == NSRange(location: 7, length: 4))
        #expect(context.emojiQuery == "smi")
        #expect(provider.completions(for: context) == [":smile:"])
    }

    @Test func markdownImageRequestsIncludeDocumentRelativeMetadata() throws {
        let documentURL = try #require(URL(string: "file:///Users/example/Documents/note.md"))
        let state = MarkdownDisplayService.makeDisplayState(
            from: "![Local](images/photo.png)",
            mode: .wysiwyg,
            documentURL: documentURL
        )
        let imageRole = try #require(state.segments.compactMap { segment -> MarkdownDisplayAtomRole? in
            if case .atom(let role) = segment.kind { return role }
            return nil
        }.first)
        guard case .markdownImage(let request) = imageRole else {
            Issue.record("Expected markdown image atom")
            return
        }

        #expect(request.documentURL == documentURL)
        #expect(request.documentRelativeResolvedSource == "file:///Users/example/Documents/images/photo.png")
        #expect(request.resolvedSource == "file:///Users/example/Documents/images/photo.png")
    }

    @Test func imagePathResolverReceivesRootUrlAndDocumentUrl() throws {
        let documentURL = try #require(URL(string: "https://docs.example.com/posts/note.md"))
        let rootURL = "https://static.example.com/assets"
        let rootRequest = MarkdownImageRequest(
            altText: "Root",
            source: "/blog/img.png",
            frontMatter: MarkdownFrontMatter(values: [
                "image-root-url": rootURL,
                "image-copy-destination": "media"
            ]),
            documentURL: documentURL
        )
        let relativeRequest = MarkdownImageRequest(
            altText: "Relative",
            source: "media/img.png",
            documentURL: documentURL
        )
        let resolver = MarkdownDefaultImagePathResolver()

        #expect(rootRequest.imageRootURL == rootURL)
        #expect(rootRequest.imageCopyDestination == "media")
        #expect(resolver.resolveImagePath(MarkdownImagePathContext(request: rootRequest))?.source
            == "https://static.example.com/assets/blog/img.png")
        #expect(resolver.resolveImagePath(MarkdownImagePathContext(request: relativeRequest))?.source
            == "https://docs.example.com/posts/media/img.png")
    }

    @Test func syntaxExtensionFlagsCanDisableNonStandardSyntax() throws {
        let text = """
        ==highlight== H~2~O X^2^ :smile: <u>raw</u> &amp; <img src="sample.png" alt="Sample"> <iframe src="embed.html"></iframe>
        """
        let configuration = MarkdownCoreConfiguration(
            editingMode: .wysiwyg,
            syntaxExtensions: .disabled
        )
        let defaultDocument = MarkdownParsedDocument.parse(text)
        let disabledDocument = MarkdownParsedDocument.parse(text, configuration: configuration)
        let disabledKinds = Set(disabledDocument.tokens.map(\.kind))
        let state = MarkdownDisplayService.makeDisplayState(
            from: text,
            mode: .wysiwyg,
            configuration: configuration
        )
        let styles = MarkdownStylePlanner.makePlan(
            text: text,
            configuration: configuration
        ).flatMap(\.styles)

        #expect(defaultDocument.tokens.contains { $0.kind == .highlight })
        #expect(defaultDocument.tokens.contains { $0.kind == .subscriptText })
        #expect(defaultDocument.tokens.contains { $0.kind == .superscriptText })
        #expect(defaultDocument.tokens.contains { $0.kind == .emojiShortcode })
        #expect(defaultDocument.tokens.contains { $0.kind == .underline })
        #expect(defaultDocument.tokens.contains { $0.kind == .htmlEntity })
        #expect(defaultDocument.tokens.contains { $0.kind == .image })
        #expect(defaultDocument.tokens.contains { $0.kind == .htmlMedia })

        #expect(!disabledKinds.contains(.highlight))
        #expect(!disabledKinds.contains(.subscriptText))
        #expect(!disabledKinds.contains(.superscriptText))
        #expect(!disabledKinds.contains(.emojiShortcode))
        #expect(!disabledKinds.contains(.underline))
        #expect(!disabledKinds.contains(.htmlEntity))
        #expect(!disabledKinds.contains(.image))
        #expect(!disabledKinds.contains(.htmlMedia))
        #expect(state.display.contains("==highlight== H~2~O X^2^ :smile: <u>raw</u> &amp;"))
        #expect(state.display.contains(#"<img src="sample.png" alt="Sample">"#))
        #expect(state.display.contains(#"<iframe src="embed.html"></iframe>"#))
        #expect(!state.segments.contains {
            if case .atom(.markdownImage) = $0.kind { return true }
            if case .atom(.htmlMedia) = $0.kind { return true }
            return false
        })
        #expect(!styles.contains(.highlight))
        #expect(!styles.contains(.subscriptText))
        #expect(!styles.contains(.superscriptText))
        #expect(!styles.contains(.underline))
        #expect(!styles.contains {
            if case .imageAttachment = $0 { return true }
            return false
        })
    }

    @Test func tokenizerPromotesDiagramAndMathFenceAliases() throws {
        let text = """
        ```flow
        st=>start: Start
        ```

        ```sequence
        Alice->Bob: Hello
        ```

        ```seq
        Alice->Bob: Hi
        ```

        ```math
        x^2
        ```

        ```katex
        y^2
        ```

        ```latex
        z^2
        ```
        """
        let document = MarkdownParsedDocument.parse(text)
        let mermaidTokens = document.tokens.filter { $0.kind == .mermaidBlock }
        let latexTokens = document.tokens.filter { $0.kind == .blockLatex }
        let plans = MarkdownStylePlanner.makePlan(text: text, tokens: document.tokens, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let imageRoles = plans.flatMap(\.styles).compactMap { style -> ImageRole? in
            if case .imageAttachment(let role) = style { return role }
            return nil
        }
        let firstMermaidToken = try #require(mermaidTokens.first)
        let firstRequest = try #require(MarkdownTokenizer.mermaidDiagramRequest(
            from: firstMermaidToken,
            in: text
        ))

        #expect(mermaidTokens.count == 3)
        #expect(latexTokens.count == 3)
        #expect(mermaidTokens.map { MarkdownTokenizer.extractLanguage(from: $0, in: text) } == [
            "flow", "sequence", "seq"
        ])
        #expect(latexTokens.map { MarkdownTokenizer.extractLanguage(from: $0, in: text) } == [
            "math", "katex", "latex"
        ])
        #expect(firstRequest.language == "flow")
        #expect(firstRequest.source.contains("st=>start"))
        #expect(imageRoles.contains {
            if case .mermaidDiagram(let request) = $0 {
                return request.language == "sequence" && request.source.contains("Alice->Bob")
            }
            return false
        })
        #expect(imageRoles.filter {
            if case .latexBlock = $0 { return true }
            return false
        }.count == 3)
    }

    @Test func tokenizerParsesParenAndBracketLatexDelimiters() throws {
        let text = """
        Inline \\(x^2 + y^2 = z^2\\) and dollar $a_b$.

        \\[
        \\sum_{i=0}^{n} x_i
        \\]

        `\\(ignored\\)` and `\\[ignored\\]`
        """
        let document = MarkdownParsedDocument.parse(text)
        let inlineLatexTokens = document.tokens.filter { $0.kind == .inlineLatex }
        let blockLatexTokens = document.tokens.filter { $0.kind == .blockLatex }
        let inlineCodeTokens = document.tokens.filter { $0.kind == .inlineCode }
        let plans = MarkdownStylePlanner.makePlan(text: text, tokens: document.tokens, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let imageRoles = plans.flatMap(\.styles).compactMap { style -> ImageRole? in
            if case .imageAttachment(let role) = style { return role }
            return nil
        }
        let state = MarkdownDisplayService.makeDisplayState(from: text, mode: .wysiwyg)
        let atomRoles = state.segments.compactMap { segment -> MarkdownDisplayAtomRole? in
            if case .atom(let role) = segment.kind { return role }
            return nil
        }
        let nsText = text as NSString
        let parenToken = try #require(inlineLatexTokens.first {
            $0.range == nsText.range(of: #"\(x^2 + y^2 = z^2\)"#)
        })
        let bracketToken = try #require(blockLatexTokens.first)

        #expect(inlineLatexTokens.count == 2)
        #expect(blockLatexTokens.count == 1)
        #expect(nsText.substring(with: parenToken.contentRange) == "x^2 + y^2 = z^2")
        #expect(parenToken.markerRanges.map(\.length) == [2, 2])
        #expect(nsText.substring(with: bracketToken.contentRange).contains("\\sum_{i=0}^{n}"))
        #expect(bracketToken.markerRanges.map(\.length) == [2, 2])
        #expect(!inlineLatexTokens.contains { token in
            inlineCodeTokens.contains { NSIntersectionRange(token.range, $0.range).length > 0 }
        })
        #expect(!blockLatexTokens.contains { token in
            inlineCodeTokens.contains { NSIntersectionRange(token.range, $0.range).length > 0 }
        })
        #expect(imageRoles.contains { if case .latexInline(_) = $0 { return true } else { return false } })
        #expect(imageRoles.contains { if case .latexBlock(_) = $0 { return true } else { return false } })
        #expect(atomRoles.contains(.latexInline))
        #expect(atomRoles.contains(.latexBlock))
    }

    @Test func doubleDollarLineBoundariesChooseBlockOrInlineLatex() throws {
        let text = """
        Inline $$a + b$$ math.

        $$
        c + d
        $$
        """
        let document = MarkdownParsedDocument.parse(text)
        let inlineLatex = document.tokens.filter { $0.kind == .inlineLatex }
        let blockLatex = document.tokens.filter { $0.kind == .blockLatex }
        let nsText = text as NSString
        let inlineToken = try #require(inlineLatex.first {
            nsText.substring(with: $0.range) == "$$a + b$$"
        })
        let blockToken = try #require(blockLatex.first)

        #expect(inlineLatex.count == 1)
        #expect(blockLatex.count == 1)
        #expect(inlineToken.markerRanges.map(\.length) == [2, 2])
        #expect(nsText.substring(with: blockToken.contentRange).contains("c + d"))
    }

    @Test func diagramAliasesExposeCanonicalDiagramKind() throws {
        let requests = [
            MermaidDiagramRequest(source: "graph TD", language: "mermaid"),
            MermaidDiagramRequest(source: "st=>start: Start", language: "flow"),
            MermaidDiagramRequest(source: "Alice->Bob: Hi", language: "sequence"),
            MermaidDiagramRequest(source: "A -> B", language: "custom")
        ]

        #expect(requests.map(\.kind) == [.mermaid, .flowchart, .sequence, .custom("custom")])
    }

    @Test func stylePlannerEmitsBlockExtensionStyles() {
        let text = """
        ---
        title: Markdown sample
        ---

        [toc]

        [========]
        """
        let plans = MarkdownStylePlanner.makePlan(text: text, configuration: MarkdownCoreConfiguration(editingMode: .wysiwyg))
        let styles = plans.flatMap(\.styles)

        #expect(styles.contains(.spellingSuppressed))
        #expect(styles.contains(.imageAttachment(.pageBreak)))
        #expect(styles.contains {
            if case .imageAttachment(.tableOfContents) = $0 { return true }
            return false
        })
        #expect(styles.contains(.font(.code)))
        #expect(styles.contains(.mutedText))
    }

    @Test func blockExtensionsAreIgnoredInsideCode() {
        let text = """
        ```markdown
        ---
        [toc]
        [========]
        Heading
        =======
        > [!NOTE] callout
        ==highlight==
        H~2~O
        X^2^
        <u>underline</u>
        <sub>2</sub>
        <sup>2</sup>
        <mark>mark</mark>
        <abbr title="ignored">HTML</abbr>
        <div>ignored</div>
        <img src="ignored.png">
        <iframe src="ignored"></iframe>
        &amp;
        ```
        """
        let tokens = MarkdownTokenizer.parseTokens(in: text)

        #expect(tokens.contains { $0.kind == .codeBlock })
        #expect(!tokens.contains { $0.kind == .yamlFrontMatter })
        #expect(!tokens.contains { $0.kind == .tocMarker })
        #expect(!tokens.contains { $0.kind == .pageBreak })
        #expect(!tokens.contains { $0.kind == .heading })
        #expect(!tokens.contains { $0.kind == .callout })
        #expect(!tokens.contains { $0.kind == .highlight })
        #expect(!tokens.contains { $0.kind == .subscriptText })
        #expect(!tokens.contains { $0.kind == .superscriptText })
        #expect(!tokens.contains { $0.kind == .underline })
        #expect(!tokens.contains { $0.kind == .htmlInline })
        #expect(!tokens.contains { $0.kind == .htmlBlock })
        #expect(!tokens.contains { $0.kind == .htmlEntity })
        #expect(!tokens.contains { $0.kind == .image })
        #expect(!tokens.contains { $0.kind == .htmlMedia })
    }
}
