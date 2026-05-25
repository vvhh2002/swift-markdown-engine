// swift-tools-version: 5.9
import PackageDescription

// MarkdownEngine — a TextKit-2 backed Markdown editor engine for Apple platforms.
//
// Embedders import `MarkdownEngine` and supply their own adapters that
// conform to the engine's service protocols (`WikiLinkResolver`,
// `EmbeddedImageProvider`, `SyntaxHighlighter` / `SyntaxHighlightingService`,
// `LatexRenderer`, `MermaidDiagramRenderer`, `MarkdownCompletionProvider`).
// The base editor products avoid optional rendering dependencies.
//
// Users who want turnkey adapters for higher-friction services can additionally
// depend on `MarkdownEngineCodeBlocks`, `MarkdownEngineLatex`, and/or
// `MarkdownEngineDiagrams`. Those products are opt-in: the core
// `MarkdownEngine` library stays free of those transitive dependencies at link
// time.
let package = Package(
    name: "MarkdownEngine",
    platforms: [
        .macOS(.v14),
        .iOS(.v16),
    ],
    products: [
        .library(name: "MarkdownEngineCore", targets: ["MarkdownEngineCore"]),
        .library(name: "MarkdownEngineAppKit", targets: ["MarkdownEngineAppKit"]),
        .library(name: "MarkdownEngineUIKit", targets: ["MarkdownEngineUIKit"]),
        .library(name: "MarkdownEngine", targets: ["MarkdownEngine"]),
        .library(name: "MarkdownEngineCodeBlocks", targets: ["MarkdownEngineCodeBlocks"]),
        .library(name: "MarkdownEngineLatex", targets: ["MarkdownEngineLatex"]),
        .library(name: "MarkdownEngineDiagrams", targets: ["MarkdownEngineDiagrams"]),
    ],
    dependencies: [
        .package(url: "https://github.com/smittytone/HighlighterSwift", from: "3.0.0"),
        .package(url: "https://github.com/mgriebling/SwiftMath", from: "1.7.0"),
    ],
    targets: [
        .target(name: "MarkdownEngineCore"),
        .target(
            name: "MarkdownEngineTextKit2Support",
            dependencies: ["MarkdownEngineCore"]
        ),
        .target(
            name: "MarkdownEngineAppKit",
            dependencies: ["MarkdownEngineCore", "MarkdownEngineTextKit2Support"]
        ),
        .target(
            name: "MarkdownEngineUIKit",
            dependencies: ["MarkdownEngineCore", "MarkdownEngineTextKit2Support"]
        ),
        .target(
            name: "MarkdownEngine",
            dependencies: [
                "MarkdownEngineCore",
                .target(name: "MarkdownEngineAppKit", condition: .when(platforms: [.macOS])),
                .target(name: "MarkdownEngineUIKit", condition: .when(platforms: [.iOS])),
            ]
        ),
        .target(
            name: "MarkdownEngineCodeBlocks",
            dependencies: [
                .target(name: "MarkdownEngineAppKit", condition: .when(platforms: [.macOS])),
                .target(name: "MarkdownEngineUIKit", condition: .when(platforms: [.iOS])),
                .product(name: "Highlighter", package: "HighlighterSwift"),
            ]
        ),
        .target(
            name: "MarkdownEngineLatex",
            dependencies: [
                "MarkdownEngineCore",
                .target(name: "MarkdownEngineAppKit", condition: .when(platforms: [.macOS])),
                .target(name: "MarkdownEngineUIKit", condition: .when(platforms: [.iOS])),
                .product(name: "SwiftMath", package: "SwiftMath"),
            ]
        ),
        .target(
            name: "MarkdownEngineDiagrams",
            dependencies: [
                .target(name: "MarkdownEngineAppKit", condition: .when(platforms: [.macOS])),
                .target(name: "MarkdownEngineUIKit", condition: .when(platforms: [.iOS])),
            ],
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "MarkdownEngineTests",
            dependencies: [
                "MarkdownEngineCore",
                "MarkdownEngineCodeBlocks",
                "MarkdownEngineLatex",
                "MarkdownEngineDiagrams",
                "MarkdownEngine",
                .target(name: "MarkdownEngineAppKit", condition: .when(platforms: [.macOS])),
                .target(name: "MarkdownEngineUIKit", condition: .when(platforms: [.iOS])),
            ]
        )
    ]
)
