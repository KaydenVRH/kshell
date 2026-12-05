// swift-tools-version: 6.0
import PackageDescription

// A spike: does a WebKit browser with uBO Lite cover YouTube, downloads and
// school work? Its own package so it never touches kshell's build.
let package = Package(
    name: "kbrowse",
    platforms: [
        .macOS("15.4")
    ],
    targets: [
        .executableTarget(
            name: "kbrowse",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
