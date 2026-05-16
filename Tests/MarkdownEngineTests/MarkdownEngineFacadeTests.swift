#if canImport(SwiftUI)
import SwiftUI
import Testing
import MarkdownEngine

@Suite("MarkdownEngine facade")
struct MarkdownEngineFacadeTests {
#if canImport(AppKit)
    @MainActor
    @Test func markdownEngineProductExposesUnifiedAppKitEditor() {
        let editor = MarkdownEditor(text: .constant("# Title"))
        let native = NativeTextViewWrapper(text: .constant("# Title"))

        #expect(MemoryLayout.size(ofValue: editor) > 0)
        #expect(MemoryLayout.size(ofValue: native) > 0)
    }
#elseif canImport(UIKit)
    @MainActor
    @Test func markdownEngineProductExposesUnifiedUIKitEditor() {
        let editor = MarkdownEditor(text: .constant("# Title"))
        let native = NativeUITextViewWrapper(text: .constant("# Title"))

        #expect(MemoryLayout.size(ofValue: editor) > 0)
        #expect(MemoryLayout.size(ofValue: native) > 0)
    }
#endif
}
#endif
