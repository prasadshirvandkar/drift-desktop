// swift-tools-version:5.10
import PackageDescription

import Foundation

// Drift runs on Chromium's own engine (docs/chromium-engine.md): the DriftCEF module is DriftCEF.h
// alone, its classes in the engine's "Drift Framework". DRIFT_CHROMIUM_FRAMEWORKS names the
// engine's Frameworks folder (scripts/build-drift-chromium.sh sets it); without it, the Chromium
// checkout's build, or the published engine scripts/fetch-engine.sh put in vendor/engine-<arch>.
func defaultEngineFrameworks() -> String {
    #if arch(arm64)
    let arch = "arm64"
    #else
    let arch = "x86_64"
    #endif
    let checkout = "\(NSHomeDirectory())/chromium.noindex/src/out/Drift/Drift.app/Contents/Frameworks"
    if FileManager.default.fileExists(atPath: checkout) { return checkout }
    return "\(Context.packageDirectory)/vendor/engine-\(arch)/Drift.app/Contents/Frameworks"
}
let engineFrameworks = Context.environment["DRIFT_CHROMIUM_FRAMEWORKS"] ?? defaultEngineFrameworks()

let package = Package(
    name: "Drift",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Drift", targets: ["Drift"]),
    ],
    // Models and decisions that need no AppKit or the engine, with tests that run without it.
    dependencies: [.package(path: "Packages/DriftCore")],
    targets: [
        // The engine's Objective-C interface (DriftCEF.h), implemented in Drift Framework.
        .target(
            name: "DriftCEF",
            path: "Sources/DriftEngineChromium",
            publicHeadersPath: "include",
            linkerSettings: [
                .unsafeFlags(["-F", engineFrameworks, "-framework", "Drift Framework"]),
                .linkedFramework("AppKit"),
            ]),
        // The browser itself: AppKit window, SwiftUI sidebar and command bar.
        .executableTarget(
            name: "Drift",
            dependencies: ["DriftCEF", .product(name: "DriftCore", package: "DriftCore")],
            path: "Sources/Drift",
            swiftSettings: [.unsafeFlags(["-Onone"], .when(configuration: .debug))],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
