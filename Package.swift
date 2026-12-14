// swift-tools-version: 6.0
import Foundation
import PackageDescription

// The executable carries an Info.plist in its __TEXT segment: it has no bundle,
// and macOS reads the bundle id and the calendar-access reason from there.
let infoPlist = Context.packageDirectory + "/Support/Info.plist"

// Add-ons: panels for tools of your own, kept out of this repo, compiled in
// from a folder linked at Sources/KShellCore/AddOns (see AddOns.swift).
let addOns = FileManager.default.fileExists(atPath: Context.packageDirectory + "/Sources/KShellCore/AddOns")

let package = Package(
    name: "kshell",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "kshell", targets: ["kshell"]),
        .library(name: "KShellCore", targets: ["KShellCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/LebJe/TOMLKit.git", from: "0.6.0"),
        // The quick terminal's emulator (MIT): a real xterm, PTY and all.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", .upToNextMinor(from: "1.21.0")),
    ],
    targets: [
        .target(
            name: "KShellCore",
            dependencies: [
                .product(name: "TOMLKit", package: "TOMLKit"),
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)] + (addOns ? [.define("KSHELL_ADDONS")] : [])
        ),
        .executableTarget(
            name: "kshell",
            dependencies: ["KShellCore"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
                              "-Xlinker", infoPlist]),
            ]
        ),
        .testTarget(
            name: "KShellCoreTests",
            dependencies: ["KShellCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
