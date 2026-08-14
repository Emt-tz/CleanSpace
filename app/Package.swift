// swift-tools-version:5.9
import PackageDescription
import Foundation

// Path to the Rust static library output, resolved relative to this package
// file so the build works on any machine/clone location — not just the one
// it was originally authored on.
let rustLibDir = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("../core/target/release")
    .standardizedFileURL
    .path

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
