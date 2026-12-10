import XCTest
@testable import KShellCore

/// The config a new install starts from.
final class ExampleConfigTests: XCTestCase {
    private func read(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("config/" + name), encoding: .utf8)
    }

    /// kshell is driven by Chameleon: it's what a new install wears, and the
    /// only theme it ships.
    func testShipsChameleonAlone() throws {
        let config = try ShellConfig.parse(toml: try read("config.example.toml"))
        XCTAssertEqual(config.themeLauncher.themes.map(\.name), ["Chameleon"])
        XCTAssertTrue(config.themeLauncher.themes[0].fromWallpaper)
        XCTAssertEqual(config.theme.name, "Chameleon")
    }

    /// No key set twice in one table: TOMLKit lets the second win, but it's
    /// invalid TOML (Moss once had two backgrounds), and stricter readers —
    /// a user's own scripts — refuse the whole file.
    func testNoKeyIsSetTwice() throws {
        for name in ["config.example.toml", "themes-archive.toml"] {
            var seen = Set<String>()
            for raw in try read(name).components(separatedBy: "\n") {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("[") { seen = []; continue }
                guard !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
                let key = line[..<equals].trimmingCharacters(in: .whitespaces)
                XCTAssertFalse(seen.contains(key), "\(name): `\(key)` set twice in one table")
                seen.insert(key)
            }
        }
    }

    /// The archive still reads, for anyone bringing a theme back.
    func testTheArchiveReads() throws {
        let archive = try ShellConfig.parse(toml: try read("themes-archive.toml"))
        XCTAssertTrue(archive.themeLauncher.themes.contains { $0.name == "Dusk" })
        XCTAssertFalse(archive.themeLauncher.themes.contains { $0.fromWallpaper })
    }
}
