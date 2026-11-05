// swift-tools-version:5.10
import PackageDescription

// Drift's decisions that need no window and no Chromium: models, Arc import mapping, layout
// arithmetic. A package of its own so `swift test --package-path Packages/DriftCore` builds
// and runs without vendor/cef (a target in the root package would build CEF first).
let package = Package(
    name: "DriftCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DriftCore", targets: ["DriftCore"]),
    ],
    targets: [
        .target(name: "DriftCore"),
        .testTarget(name: "DriftCoreTests", dependencies: ["DriftCore"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageVersions: [.v5]
)
