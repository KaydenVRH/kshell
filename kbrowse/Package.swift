// swift-tools-version: 6.0
import PackageDescription

// kbrowse: its own package (its own app), built on kshell's core for the
// panel it lives in — the theme's glass, outline and motion.
let package = Package(
    name: "kbrowse",
    platforms: [
        .macOS("15.4")
    ],
    dependencies: [
        .package(name: "kshell", path: ".."),
    ],
    targets: [
        .executableTarget(
            name: "kbrowse",
            dependencies: [
                .product(name: "KShellCore", package: "kshell"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
