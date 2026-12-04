// swift-tools-version: 6.0
import Foundation
import PackageDescription

let packageDirectory = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .path
let backendLibraryDirectory = "\(packageDirectory)/Backend/target/release"

let package = Package(
    name: "Inkdown",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Inkdown", targets: ["Inkdown"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mgriebling/SwiftMath.git", exact: "1.7.3"),
        .package(url: "https://github.com/nodes-app/swift-markdown-engine", exact: "0.16.0"),
    ],
    targets: [
        .systemLibrary(
            name: "CInkdownBackend",
            path: "Sources/CInkdownBackend"
        ),
        .target(
            name: "InkdownCore",
            dependencies: ["CInkdownBackend"],
            path: "Sources/InkdownCore",
            linkerSettings: [
                .unsafeFlags(["-L", backendLibraryDirectory]),
            ]
        ),
        .executableTarget(
            name: "Inkdown",
            dependencies: [
                "InkdownCore",
                .product(name: "SwiftMath", package: "SwiftMath"),
                .product(name: "MarkdownEngine", package: "swift-markdown-engine"),
                .product(name: "MarkdownEngineCodeBlocks", package: "swift-markdown-engine"),
                .product(name: "MarkdownEngineLatex", package: "swift-markdown-engine"),
            ],
            path: "Sources/Inkdown",
            resources: [
                .copy("Resources/mermaid.min.js")
            ]
        ),
        .testTarget(
            name: "InkdownCoreTests",
            dependencies: [
                "InkdownCore",
                "Inkdown",
                .product(name: "SwiftMath", package: "SwiftMath"),
            ],
            path: "Tests/InkdownCoreTests"
        ),
    ]
)
