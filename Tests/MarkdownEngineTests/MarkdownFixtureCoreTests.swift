import Foundation
import Testing
import MarkdownEngineCore

@Suite("Markdown Sample Fixtures")
struct MarkdownFixtureCoreTests {
    private struct Fixture {
        let url: URL
        let relativePath: String
        let text: String
    }

    @Test func loadsAllSampleFixturesWithoutCrashing() throws {
        let fixtures = try Self.loadFixtures()

        #expect(fixtures.count >= 15)
        for fixture in fixtures {
            let parsed = MarkdownParsedDocument.parse(fixture.text)
            let tokens = MarkdownTokenizer.parseTokens(in: fixture.text)
            let markup = MarkdownMarkupParser.parse(fixture.text, tokens: tokens)
            let sourceState = MarkdownDisplayService.makeDisplayState(from: fixture.text, mode: .source)
            let wysiwygState = MarkdownDisplayService.makeDisplayState(from: fixture.text, mode: .wysiwyg)

            #expect(parsed.text == fixture.text)
            #expect(tokens == parsed.tokens)
            #expect(markup.range == parsed.markup.range)
            #expect(sourceState.storage == fixture.text)
            #expect(wysiwygState.storage == fixture.text)
            #expect(!Self.tokenCounts(tokens).isEmpty || fixture.text.isEmpty)
        }
    }

    @Test func fixtureTokensHaveValidRanges() throws {
        for fixture in try Self.loadFixtures() {
            let nsText = fixture.text as NSString
            let document = MarkdownParsedDocument.parse(fixture.text)

            for token in document.tokens {
                #expect(Self.isValid(token.range, in: nsText))
                #expect(Self.isValid(token.contentRange, in: nsText))
                for markerRange in token.markerRanges {
                    #expect(Self.isValid(markerRange, in: nsText))
                }
            }

            Self.validateMarkupRanges(document.markup, in: nsText)
        }
    }

    @Test func fixtureDisplayMappingsAreValid() throws {
        for fixture in try Self.loadFixtures() {
            let sourceState = MarkdownDisplayService.makeDisplayState(from: fixture.text, mode: .source)
            let wysiwygState = MarkdownDisplayService.makeDisplayState(from: fixture.text, mode: .wysiwyg)

            Self.validateDisplayMapping(sourceState)
            Self.validateDisplayMapping(wysiwygState)
        }
    }

    @Test func representativeFixturesExposeExpectedFeatureSummaries() throws {
        let fixtures = Dictionary(uniqueKeysWithValues: try Self.loadFixtures().map { ($0.relativePath, $0) })
        let expectations: [String: [MarkdownTokenKind: Int]] = [
            "Markdown test.md": [
                .heading: 1,
                .link: 1,
                .tocMarker: 1,
                .codeBlock: 1
            ],
            "markdown格式测试.md": [
                .yamlFrontMatter: 1,
                .heading: 1,
                .image: 1,
                .tocMarker: 1,
                .link: 1
            ],
            "editor-reference/Markdown Reference.md": [
                .heading: 1,
                .link: 1,
                .codeBlock: 1,
                .footnoteReference: 1,
                .footnoteDefinition: 1
            ],
            "editor-reference/Table Editing.md": [
                .heading: 1,
                .link: 1,
                .codeBlock: 2,
                .image: 1,
                .listItem: 1
            ],
            "editor-reference/Draw Diagrams With Markdown.md": [
                .heading: 1,
                .link: 1,
                .image: 1
            ],
            "editor-reference/Use Images.md": [
                .heading: 1,
                .link: 1,
                .image: 1,
                .listItem: 1
            ]
        ]

        for (relativePath, minimumCounts) in expectations {
            let fixture = try #require(fixtures[relativePath])
            let counts = Self.tokenCounts(MarkdownTokenizer.parseTokens(in: fixture.text))

            for (kind, minimumCount) in minimumCounts {
                let actualCount = counts[kind] ?? 0
                #expect(
                    actualCount >= minimumCount,
                    "\(relativePath) expected at least \(minimumCount) \(kind) token(s), found \(actualCount)"
                )
            }
        }
    }

    private static func loadFixtures() throws -> [Fixture] {
        let sampleRoot = packageRoot().appendingPathComponent("fixtures/sample")
        let enumerator = FileManager.default.enumerator(
            at: sampleRoot,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )

        var fixtures: [Fixture] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "md" else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            fixtures.append(Fixture(
                url: url,
                relativePath: url.path.replacingOccurrences(of: sampleRoot.path + "/", with: ""),
                text: text
            ))
        }

        return fixtures.sorted { $0.relativePath < $1.relativePath }
    }

    private static func packageRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static func tokenCounts(_ tokens: [MarkdownToken]) -> [MarkdownTokenKind: Int] {
        Dictionary(grouping: tokens, by: \.kind).mapValues(\.count)
    }

    private static func validateMarkupRanges(_ node: MarkdownMarkupNode, in nsText: NSString) {
        #expect(Self.isValid(node.range, in: nsText))
        #expect(Self.isValid(node.sourceRange.nsRange, in: nsText))
        if let contentRange = node.contentRange {
            #expect(Self.isValid(contentRange, in: nsText))
        }
        for markerRange in node.markerRanges {
            #expect(Self.isValid(markerRange, in: nsText))
        }
        for child in node.children {
            validateMarkupRanges(child, in: nsText)
        }
    }

    private static func validateDisplayMapping(_ state: MarkdownDisplayState) {
        let nsStorage = state.storage as NSString
        let nsDisplay = state.display as NSString

        for segment in state.segments {
            #expect(Self.isValid(segment.storageRange, in: nsStorage))
            #expect(Self.isValid(segment.displayRange, in: nsDisplay))
        }

        let displayLocations = Set(
            [0, nsDisplay.length]
                + state.segments.flatMap { segment in
                    [
                        segment.displayRange.location,
                        NSMaxRange(segment.displayRange),
                        segment.displayRange.location + segment.displayRange.length / 2
                    ]
                }
        )
        for location in displayLocations {
            let storageLocation = state.storageLocation(forDisplayLocation: location, edge: .start)
            #expect(storageLocation >= 0)
            #expect(storageLocation <= nsStorage.length)
        }

        let storageLocations = Set(
            [0, nsStorage.length]
                + state.segments.flatMap { segment in
                    [
                        segment.storageRange.location,
                        NSMaxRange(segment.storageRange),
                        segment.storageRange.location + segment.storageRange.length / 2
                    ]
                }
        )
        for location in storageLocations {
            let displayLocation = state.displayLocation(forStorageLocation: location, edge: .start)
            #expect(displayLocation >= 0)
            #expect(displayLocation <= nsDisplay.length)
        }
    }

    private static func isValid(_ range: NSRange, in text: NSString) -> Bool {
        range.location != NSNotFound
            && range.location >= 0
            && range.length >= 0
            && NSMaxRange(range) <= text.length
    }
}
