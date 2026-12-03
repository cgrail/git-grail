// swift-tools-version:6.4
import PackageDescription

// The app itself builds from GitGrail.xcodeproj. This package holds its core and the tests.
// The diff colors the code with tree-sitter: one grammar package per language.
let package = Package(
    name: "GitGrail",
    platforms: [.macOS(.v14)],
    products: [.library(name: "GrailCore", targets: ["GrailCore"])],
    dependencies: [
        .package(url: "https://github.com/ChimeHQ/SwiftTreeSitter", from: "0.25.0"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-java", from: "0.23.5"),
        // 0.25.0 leaves out its scanner.c in a Swift build and does not link.
        .package(url: "https://github.com/tree-sitter/tree-sitter-javascript", exact: "0.23.1"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-typescript", from: "0.23.2"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-json", from: "0.24.8"),
        .package(url: "https://github.com/tree-sitter-grammars/tree-sitter-xml", from: "0.7.0"),
        // Later tags get SwiftTreeSitter from another URL, which clashes with the URL of the other grammars.
        .package(url: "https://github.com/tree-sitter-grammars/tree-sitter-markdown", exact: "0.5.1"),
        // The tags without "-with-generated-files" have no parser.c.
        .package(url: "https://github.com/alex-pinkus/tree-sitter-swift", exact: "0.7.4-with-generated-files"),
    ],
    targets: [
        .target(name: "GrailCore", dependencies: [
            "SwiftTreeSitter",
            .product(name: "TreeSitterJava", package: "tree-sitter-java"),
            .product(name: "TreeSitterJavaScript", package: "tree-sitter-javascript"),
            .product(name: "TreeSitterTypeScript", package: "tree-sitter-typescript"),
            .product(name: "TreeSitterJSON", package: "tree-sitter-json"),
            .product(name: "TreeSitterXML", package: "tree-sitter-xml"),
            .product(name: "TreeSitterMarkdown", package: "tree-sitter-markdown"),
            .product(name: "TreeSitterSwift", package: "tree-sitter-swift"),
        ]),
        .testTarget(name: "GrailCoreTests", dependencies: ["GrailCore"]),
    ]
)
