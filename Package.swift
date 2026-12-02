// swift-tools-version:6.4
import PackageDescription

// The app itself builds from GitGrail.xcodeproj. This package holds its core and the tests.
let package = Package(
    name: "GitGrail",
    platforms: [.macOS(.v14)],
    products: [.library(name: "GrailCore", targets: ["GrailCore"])],
    targets: [
        .target(name: "GrailCore"),
        .testTarget(name: "GrailCoreTests", dependencies: ["GrailCore"]),
    ]
)
