#if canImport(AppKit) && canImport(WebKit)
import AppKit
import Foundation
import MarkdownEngineAppKit
import MarkdownEngineCore
@testable import MarkdownEngineDiagrams
import Testing
import WebKit

@Suite("Mermaid web renderer")
struct MermaidWebRendererTests {
    @MainActor
    @Test func mermaidWebRendererProducesSVGAndPNG() async throws {
        let rendered = try await MermaidWebRenderer.shared.render(
            source: "graph TD\n  A[Start] --> B[Finish]",
            theme: .default,
            scale: 1
        )

        #expect(rendered.svg.contains("<svg"))
        #expect(rendered.svg.contains("Start"))
        #expect(rendered.pngData.starts(with: Data([0x89, 0x50, 0x4E, 0x47])))
        #expect(rendered.size.width > 20)
        #expect(rendered.size.height > 20)
    }

    @MainActor
    @Test func appKitRendererReturnsFallbackThenCachedWebImage() async throws {
        let renderer = AppKitMermaidWebRenderer(
            fallback: AppKitMermaidPlaceholderRenderer(maxWidth: 80, minHeight: 20),
            scale: 1
        )
        let diagram = MermaidDiagramRequest(source: "graph TD\n  A --> B")

        let first = renderer.render(diagram: diagram, theme: .default)
        #expect(first != nil)
        let initialFingerprint = renderer.fingerprint()

        try await waitForRendererChange(renderer, initialFingerprint: initialFingerprint)

        let second = renderer.render(diagram: diagram, theme: .default)
        #expect(second != nil)
        #expect(renderer.fingerprint() != initialFingerprint)
        #expect(second?.size != first?.size)
    }

    @MainActor
    @Test func appKitRendererFallsBackForInvalidMermaidSource() async throws {
        let renderer = AppKitMermaidWebRenderer(
            fallback: AppKitMermaidPlaceholderRenderer(maxWidth: 80, minHeight: 20),
            scale: 1
        )
        let diagram = MermaidDiagramRequest(source: "this is not valid mermaid")

        let result = renderer.render(diagram: diagram, theme: .default)
        #expect(result != nil)
    }

    @MainActor
    private func waitForRendererChange(
        _ renderer: AppKitMermaidWebRenderer,
        initialFingerprint: AnyHashable
    ) async throws {
        for _ in 0..<100 {
            if renderer.fingerprint() != initialFingerprint {
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        Issue.record("Timed out waiting for Mermaid renderer cache update.")
    }
}
#endif
