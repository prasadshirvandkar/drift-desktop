// swift-tools-version:5.10
import PackageDescription

// CEF (Chromium Embedded Framework) lives in vendor/cef, fetched by
// scripts/fetch-cef.sh, with its C++ wrapper built by CMake into
// vendor/cef/build/libcef_dll_wrapper. A build for the other CPU (scripts/build.sh with
// DRIFT_ARCH) points DRIFT_CEF_DIR at that CPU's copy, vendor/cef-<arch>.
let cefRoot = Context.environment["DRIFT_CEF_DIR"] ?? "\(Context.packageDirectory)/vendor/cef"

// Same flags CEF uses for its own wrapper (vendor/cef/cmake/cef_variables.cmake),
// so the ABI of the wrapper classes matches.
let cefCXXFlags: [String] = [
    "-fno-exceptions", "-fno-rtti", "-fno-threadsafe-statics",
    "-fobjc-call-cxx-cdtors", "-fno-strict-aliasing",
    "-Wno-unused-parameter", "-Wno-deprecated-declarations",
    "-I", cefRoot,
]

let cefLinkerFlags: [String] = [
    "-L\(cefRoot)/build/libcef_dll_wrapper",
]

// Sparkle, the updater framework Arc ships, lives in vendor/sparkle (scripts/fetch-sparkle.sh);
// scripts/build.sh copies Sparkle.framework into Drift.app/Contents/Frameworks.
let sparkleRoot = "\(Context.packageDirectory)/vendor/sparkle"

let package = Package(
    name: "Drift",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Drift", targets: ["Drift"]),
        .executable(name: "DriftHelper", targets: ["DriftHelper"]),
        .executable(name: "DriftPluginHost", targets: ["DriftPluginHost"]),
        // Loaded by the Dock, not by Drift; scripts/build.sh wraps it in
        // Drift.app/Contents/PlugIns/DriftDockTile.docktileplugin.
        .library(name: "DriftDockTile", type: .dynamic, targets: ["DriftDockTile"]),
    ],
    // Models and decisions that need no AppKit or CEF, with tests that run without vendor/cef.
    dependencies: [.package(path: "Packages/DriftCore")],
    targets: [
        .executableTarget(name: "DriftPluginHost", path: "Sources/DriftPluginHost",
                          linkerSettings: [.linkedFramework("JavaScriptCore")]),
        // Objective-C++ bridge between Swift and CEF.
        .target(
            name: "DriftCEF",
            path: "Sources/DriftCEF",
            publicHeadersPath: "include",
            cxxSettings: [.unsafeFlags(cefCXXFlags + ["-fobjc-arc"])],
            linkerSettings: [
                .unsafeFlags(cefLinkerFlags),
                .linkedLibrary("cef_dll_wrapper"),
                .linkedFramework("AppKit"),
                .linkedFramework("IOSurface"),
            ]
        ),
        // Subprocess executable (renderer, GPU, utility...). Bundled five
        // times as "Drift Helper*.app" inside Drift.app/Contents/Frameworks.
        .executableTarget(
            name: "DriftHelper",
            path: "Sources/DriftHelper",
            cxxSettings: [.unsafeFlags(cefCXXFlags)],
            linkerSettings: [
                .unsafeFlags(cefLinkerFlags),
                .linkedLibrary("cef_dll_wrapper"),
                .linkedFramework("AppKit"),
                .linkedFramework("IOSurface"),
            ]
        ),
        // Dock tile plug-in: keeps the icon picked in Settings after Drift quits.
        .target(
            name: "DriftDockTile",
            path: "Sources/DriftDockTile",
            linkerSettings: [.linkedFramework("AppKit")]
        ),
        // The browser itself: AppKit window, SwiftUI sidebar and command bar.
        .executableTarget(
            name: "Drift",
            dependencies: ["DriftCEF", .product(name: "DriftCore", package: "DriftCore")],
            path: "Sources/Drift",
            swiftSettings: [.unsafeFlags(["-F", sparkleRoot]), .unsafeFlags(["-Onone"], .when(configuration: .debug))],
            linkerSettings: [.unsafeFlags(["-F", sparkleRoot, "-framework", "Sparkle",
                                           "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
    ],
    swiftLanguageVersions: [.v5],
    cxxLanguageStandard: .cxx20
)
