// swift-tools-version:5.9
import PackageDescription

// Absolute path to the Rust static library output. Kept absolute so the app
// links the same way whether built from the CLI or an IDE.
let rustLibDir = "/Users/apple/Documents/GitHub/mac_app/core/target/release"

let package = Package(
    name: "CleanSpace",
    platforms: [.macOS(.v13)],
    targets: [
        // C target that exposes the Rust engine's header as an importable module.
        .target(
            name: "CCleanSpaceCore",
            path: "Sources/CCleanSpaceCore"
        ),
        // The SwiftUI application.
        .executableTarget(
            name: "CleanSpace",
            dependencies: ["CCleanSpaceCore"],
            path: "Sources/CleanSpace",
            linkerSettings: [
                .unsafeFlags([
                    "-L", rustLibDir,
                    "-lcleanspace_core",
                    "-liconv",
                ]),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("Security"),
            ]
        ),
    ]
)
