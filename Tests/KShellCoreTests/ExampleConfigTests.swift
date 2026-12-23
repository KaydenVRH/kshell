import XCTest
@testable import KShellCore

/// The config a new install starts from.
final class ExampleConfigTests: XCTestCase {
    private func read(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("config/" + name), encoding: .utf8)
    }

    /// kshell is driven by Chameleon: it's what a new install wears. Beside
    /// it ship three flagships, Arcane, Eclipse and Neon, to show what a theme
    /// can be; the rest of their variants hang off their cards.
    func testShipsChameleonAndFourFlagships() throws {
        let config = try ShellConfig.parse(toml: try read("config.example.toml"))
        let themes = config.themeLauncher.themes
        XCTAssertEqual(themes.filter { $0.variantOf == nil }.map(\.name), ["Chameleon", "Arcane", "Eclipse", "Astral", "Neon"])
        XCTAssertTrue(themes[0].fromWallpaper)
        XCTAssertEqual(config.theme.name, "Chameleon")
        XCTAssertEqual(Set(themes.compactMap(\.variantOf)), ["Arcane", "Eclipse", "Astral", "Neon"])
    }

    /// Every shipped theme's kitty, neovim and Claude Code files are in
    /// themes/, so putting one on never points at something missing.
    func testShippedThemesHaveTheirFiles() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let config = try ShellConfig.parse(toml: try read("config.example.toml"))
        func exists(_ path: String) -> Bool {
            FileManager.default.fileExists(atPath: root.appendingPathComponent("themes/" + path).path)
        }
        for theme in config.themeLauncher.themes where !theme.fromWallpaper {
            if let kitty = theme.kitty { XCTAssertTrue(exists("kitty/" + kitty), "\(theme.name): kitty/\(kitty)") }
            if let nvim = theme.nvim { XCTAssertTrue(exists("nvim/colors/\(nvim).lua"), "\(theme.name): nvim \(nvim)") }
            if let claude = theme.claude { XCTAssertTrue(exists("claude/\(claude).json"), "\(theme.name): claude \(claude)") }
            XCTAssertNotNil(theme.shader, "\(theme.name) has no live wallpaper")
        }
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
