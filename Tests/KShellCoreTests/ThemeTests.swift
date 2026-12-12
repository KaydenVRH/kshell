import XCTest
@testable import KShellCore

final class ThemeTests: XCTestCase {
    /// What the applier would have done to the desktop: never for real in a
    /// test (it used to stop the user's live wallpaper on every run).
    private var desktopCommands: [String] = []
    private var savedDesktop = ThemeApplier.Desktop()

    override func setUp() {
        super.setUp()
        savedDesktop = ThemeApplier.desktop
        desktopCommands = []
        ThemeApplier.desktop.run = { [unowned self] in self.desktopCommands.append($0) }
        ThemeApplier.desktop.setPicture = { [unowned self] in self.desktopCommands.append("picture \($0.lastPathComponent)") }
    }

    override func tearDown() {
        ThemeApplier.desktop = savedDesktop
        super.tearDown()
    }

    private let toml = """
    [theme]
    name       = "Test"
    accent     = "#ff2a85"
    highlight  = "#00d4ff"
    foreground = "#e0d0f0"
    dim        = "#9a80aa"
    mid        = "#00d4ff"
    background = "#100018AA"

    [bar]
    background = "$background"

    [[bar.left]]
    type       = "apple"
    icon_color = "$accent"

    [theme_launcher]
    kitty_config = "/tmp/kitty.conf"

    [[theme_launcher.themes]]
    name  = "Synthwave"
    kitty = "synthwave.conf"
    nvim  = "synthwave"
    """

    func testTokensResolveEverywhere() throws {
        let config = try ShellConfig.parse(toml: toml)
        XCTAssertEqual(config.bar.background, RGBA(hex: "#100018AA"))
        XCTAssertEqual(config.left.first?.color("icon_color"), RGBA(hex: "#ff2a85"))
    }

    func testThemeMetadataParses() throws {
        let config = try ShellConfig.parse(toml: toml)
        XCTAssertEqual(config.theme.name, "Test")
        XCTAssertEqual(config.theme.dim, RGBA(hex: "#9a80aa"))
        XCTAssertEqual(config.theme.mid, RGBA(hex: "#00d4ff"))
    }

    func testThemeLauncherParses() throws {
        let config = try ShellConfig.parse(toml: toml)
        XCTAssertEqual(config.themeLauncher.kittyConfig, "/tmp/kitty.conf")
        XCTAssertEqual(config.themeLauncher.themes.count, 1)
        XCTAssertEqual(config.themeLauncher.themes.first?.name, "Synthwave")
        XCTAssertEqual(config.themeLauncher.themes.first?.nvim, "synthwave")
    }

    func testLiveWallpaperParses() throws {
        let config = try ShellConfig.parse(toml: """
        [[theme_launcher.themes]]
        name           = "Glow"
        kitty          = "glow.conf"
        nvim           = "glow"
        wallpaper      = "~/wall.jpg"
        live_wallpaper = "~/glow.mp4"
        """)
        XCTAssertEqual(config.themeLauncher.themes.first?.wallpaper, "~/wall.jpg")
        XCTAssertEqual(config.themeLauncher.themes.first?.liveWallpaper, "~/glow.mp4")
    }

    func testUnknownTokenBecomesNil() throws {
        let config = try ShellConfig.parse(toml: """
        [theme]
        accent = "#ff2a85"

        [[bar.left]]
        type       = "apple"
        icon_color = "$nope"
        """)
        XCTAssertNil(config.left.first?.color("icon_color"))
    }

    // MARK: - applying

    private func makeFixture() throws -> (URL, ThemeLauncherConfig) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("kshell-theme-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        try """
        font_size 12
        # BEGIN_KITTY_THEME
        include synthwave.conf
        # END_KITTY_THEME
        tab_bar_style powerline
        """.write(to: dir.appendingPathComponent("kitty.conf"), atomically: true, encoding: .utf8)

        try """
        vim.cmd.colorscheme("mono")
        local c = {
          bg     = "none",
          fg     = "#e0d0f0",
          dim    = "#9a80aa",
          accent = "#ff2a85",
          mid    = "#00d4ff",
        }
        """.write(to: dir.appendingPathComponent("init.lua"), atomically: true, encoding: .utf8)

        try """
        [bar]
        height = 30

        [theme]
        accent = "#ff2a85"

        [script_launcher]
        directory = "~/x"
        """.write(to: dir.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)

        var config = ThemeLauncherConfig()
        config.kittyConfig = dir.appendingPathComponent("kitty.conf").path
        config.nvimInit = dir.appendingPathComponent("init.lua").path
        config.shellConfig = dir.appendingPathComponent("config.toml").path
        // Never the real ones: the applier rewrites them when they exist. (The
        // real Claude Code settings used to be rewritten here, its custom theme
        // set back to "auto" — and the test failed whenever there was one.)
        config.bordersConfig = dir.appendingPathComponent("bordersrc").path
        config.claudeSettings = dir.appendingPathComponent("claude-settings.json").path
        // A stand-in for a tmux writer, which would recolour the running tmux.
        let tmux = dir.appendingPathComponent("tmux-theme.sh")
        try "#!/bin/sh\necho \"$@\" > \"$(dirname \"$0\")/tmux-args\"\necho theme.conf written\n"
            .write(to: tmux, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tmux.path)
        config.tmuxTheme = tmux.path
        return (dir, config)
    }

    func testApplierRewritesEachTool() throws {
        let (dir, config) = try makeFixture()
        defer { try? FileManager.default.removeItem(at: dir) }

        let theme = ThemeDefinition(
            name: "Everforest", kitty: "everforest.conf", nvim: "everforest",
            accent: "#83c092", highlight: "#7fbbb3", foreground: "#d3c6aa",
            dim: "#859289", mid: "#7fbbb3", background: "#2d353bAA"
        )
        let result = ThemeApplier.apply(theme, config: config)
        XCTAssertEqual(result.failed, [])
        XCTAssertEqual(result.changed, ["kitty", "tmux", "nvim", "kshell"])
        let tmuxArgs = try String(contentsOf: dir.appendingPathComponent("tmux-args"), encoding: .utf8)
        XCTAssertTrue(tmuxArgs.hasPrefix("Everforest #83c092"), "the palette reaches the tmux writer")
        // No shader, no live wallpaper: lwp is stopped — asked for, not done.
        XCTAssertEqual(desktopCommands, ["lwp stop"])

        let kitty = try String(contentsOf: config.kittyConfig.url, encoding: .utf8)
        XCTAssertTrue(kitty.contains("include everforest.conf"))
        XCTAssertFalse(kitty.contains("synthwave.conf"))
        XCTAssertTrue(kitty.contains("tab_bar_style powerline"), "other lines untouched")

        let nvim = try String(contentsOf: config.nvimInit.url, encoding: .utf8)
        XCTAssertTrue(nvim.contains("vim.cmd.colorscheme(\"everforest\")"))
        XCTAssertTrue(nvim.contains("fg     = \"#d3c6aa\""), "alignment preserved")
        XCTAssertTrue(nvim.contains("accent = \"#83c092\""))
        XCTAssertTrue(nvim.contains("mid    = \"#7fbbb3\""))
        XCTAssertTrue(nvim.contains("bg     = \"none\""), "bg is not part of the palette")

        let shell = try String(contentsOf: config.shellConfig.url, encoding: .utf8)
        XCTAssertTrue(shell.contains("name = \"Everforest\""))
        XCTAssertTrue(shell.contains("background = \"#2d353bAA\""))
        XCTAssertTrue(shell.contains("[script_launcher]"), "later sections kept")

        // The rewritten config must still parse, with the theme applied.
        let parsed = try ShellConfig.parse(toml: shell)
        XCTAssertEqual(parsed.bar.height, 30)
        XCTAssertEqual(parsed.theme.name, "Everforest")
        XCTAssertEqual(parsed.theme.accent, RGBA(hex: "#83c092"))
        XCTAssertEqual(parsed.scriptDirectory, "~/x")
    }

    func testVariantsParseAndWearTheirFamilysEffects() throws {
        let config = try ShellConfig.parse(toml: """
        [[theme_launcher.themes]]
        name    = "Arcane"
        variant = "Amethyst"

        [[theme_launcher.themes]]
        name       = "Arcane Bloodmoon"
        variant_of = "Arcane"

        [[theme_launcher.themes]]
        name       = "Arcane Verdant"
        variant_of = "arcane"
        variant    = "Fey"
        effects    = "neon"
        """)
        let themes = config.themeLauncher.themes
        XCTAssertEqual(themes.map(\.variantOf), [nil, "Arcane", "arcane"])
        XCTAssertEqual(themes.map(\.variantLabel), ["Amethyst", "Bloodmoon", "Fey"])
        XCTAssertNil(themes[0].effects)
        XCTAssertEqual(themes[1].effects, "arcane", "a variant wears its family's effects")
        XCTAssertEqual(themes[2].effects, "neon", "unless it says otherwise")
    }

    func testAppliedVariantKeepsItsFlagship() throws {
        let (dir, config) = try makeFixture()
        defer { try? FileManager.default.removeItem(at: dir) }

        let theme = ThemeDefinition(name: "Arcane Verdant", accent: "#3fe0a0", effects: "arcane", variantOf: "Arcane")
        XCTAssertEqual(ThemeApplier.apply(theme, config: config).failed, [])
        let shell = try String(contentsOf: config.shellConfig.url, encoding: .utf8)
        let parsed = try ShellConfig.parse(toml: shell)
        XCTAssertEqual(parsed.theme.name, "Arcane Verdant")
        XCTAssertTrue(Arcane.isArcane(parsed.theme))
        XCTAssertNotNil(Flagship(theme))
    }

    func testKittyGetsAnIncludeWhenItHasNone() throws {
        let (dir, config) = try makeFixture()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "font_size 13\ntab_bar_style powerline\n".write(to: config.kittyConfig.url, atomically: true, encoding: .utf8)

        let theme = ThemeDefinition(name: "Eclipse", kitty: "eclipse.conf")
        XCTAssertTrue(ThemeApplier.apply(theme, config: config).changed.contains("kitty"))
        let kitty = try String(contentsOf: config.kittyConfig.url, encoding: .utf8)
        XCTAssertTrue(kitty.hasPrefix("include eclipse.conf\n"), "at the top, so the rest can override it")
        XCTAssertTrue(kitty.contains("font_size 13"))

        // Applied again, it's replaced, not added twice.
        _ = ThemeApplier.apply(ThemeDefinition(name: "Neon", kitty: "neon.conf"), config: config)
        let again = try String(contentsOf: config.kittyConfig.url, encoding: .utf8)
        XCTAssertEqual(again.components(separatedBy: "include ").count, 2)
        XCTAssertTrue(again.hasPrefix("include neon.conf\n"))
    }

    func testApplierWritesKittyGlass() throws {
        let (dir, config) = try makeFixture()
        defer { try? FileManager.default.removeItem(at: dir) }

        var glassy = config
        glassy.opacity = 0.7
        glassy.blur = 40

        let mono = ThemeDefinition(
            name: "Monochrome", kitty: "bi.conf", nvim: "mono",
            accent: "#d0d0d0", highlight: "#808080", foreground: "#e0e0e0",
            dim: "#606060", mid: "#a0a0a0", background: "#1a1a1a55",
            opacity: 0.45, blur: 64
        )
        XCTAssertEqual(ThemeApplier.apply(mono, config: glassy).failed, [])

        let kitty = try String(contentsOf: config.kittyConfig.url, encoding: .utf8)
        XCTAssertTrue(kitty.contains("include bi.conf"))
        XCTAssertTrue(kitty.contains("background_opacity 0.45"))
        XCTAssertTrue(kitty.contains("background_blur 64"))

        // A theme without its own glass falls back to the launcher defaults.
        let plain = ThemeDefinition(name: "Plain", kitty: "everforest.conf", nvim: "everforest")
        _ = ThemeApplier.apply(plain, config: glassy)
        let again = try String(contentsOf: config.kittyConfig.url, encoding: .utf8)
        XCTAssertTrue(again.contains("background_opacity 0.7"))
        XCTAssertTrue(again.contains("background_blur 40"))
        XCTAssertFalse(again.contains("0.45"), "glass is replaced, not duplicated")
    }

    /// With `kitty_theme` and `nvim_theme` set, a theme goes into files of
    /// kshell's own, and kitty.conf and init.lua (kept in git, say) are left
    /// exactly as they were.
    func testThemeFilesOfItsOwnLeaveTheConfigsAlone() throws {
        let (dir, base) = try makeFixture()
        defer { try? FileManager.default.removeItem(at: dir) }
        var config = base
        config.kittyTheme = dir.appendingPathComponent("kshell-theme.conf").path
        config.nvimTheme = dir.appendingPathComponent("kshell-theme.lua").path
        config.blur = 40
        let kittyBefore = try String(contentsOf: config.kittyConfig.url, encoding: .utf8)
        let nvimBefore = try String(contentsOf: config.nvimInit.url, encoding: .utf8)

        let theme = ThemeDefinition(
            name: "Everforest", kitty: "everforest.conf", nvim: "everforest",
            accent: "#83c092", highlight: "#7fbbb3", foreground: "#d3c6aa",
            dim: "#859289", mid: "#7fbbb3", background: "#2d353bAA",
            opacity: 0.6
        )
        let result = ThemeApplier.apply(theme, config: config)
        XCTAssertEqual(result.failed, [])
        XCTAssertTrue(result.changed.contains("kitty"))
        XCTAssertTrue(result.changed.contains("nvim"))

        XCTAssertEqual(try String(contentsOf: config.kittyConfig.url, encoding: .utf8), kittyBefore)
        XCTAssertEqual(try String(contentsOf: config.nvimInit.url, encoding: .utf8), nvimBefore)

        let kitty = try String(contentsOf: URL(fileURLWithPath: config.kittyTheme!), encoding: .utf8)
        XCTAssertTrue(kitty.contains("\ninclude everforest.conf\n"))
        XCTAssertTrue(kitty.contains("\nbackground_opacity 0.6\n"), "the theme's own glass")
        XCTAssertTrue(kitty.contains("\nbackground_blur 40\n"), "the launcher's, where the theme has none")

        let nvim = try String(contentsOf: URL(fileURLWithPath: config.nvimTheme!), encoding: .utf8)
        XCTAssertTrue(nvim.contains("colorscheme = \"everforest\","))
        XCTAssertTrue(nvim.contains("fg = \"#d3c6aa\","))
        XCTAssertTrue(nvim.contains("accent = \"#83c092\","))
        XCTAssertTrue(nvim.contains("mid = \"#7fbbb3\","))
        XCTAssertTrue(nvim.hasSuffix("  },\n}\n"))

        // The next theme replaces the files whole.
        _ = ThemeApplier.apply(ThemeDefinition(name: "Mono", kitty: "bi.conf", nvim: "mono"), config: config)
        let again = try String(contentsOf: URL(fileURLWithPath: config.kittyTheme!), encoding: .utf8)
        XCTAssertTrue(again.contains("include bi.conf"))
        XCTAssertFalse(again.contains("everforest"))
        XCTAssertFalse(again.contains("background_opacity"), "no glass of its own, none set")
        let nvimAgain = try String(contentsOf: URL(fileURLWithPath: config.nvimTheme!), encoding: .utf8)
        XCTAssertTrue(nvimAgain.contains("colorscheme = \"mono\","))
        XCTAssertFalse(nvimAgain.contains("accent"), "a theme without a palette writes none")
    }

    func testThemeFileKeysParse() throws {
        let config = try ShellConfig.parse(toml: """
        [theme_launcher]
        kitty_theme = "~/.config/kitty/kshell-theme.conf"
        nvim_theme  = "~/.config/nvim/kshell-theme.lua"
        """)
        XCTAssertEqual(config.themeLauncher.kittyTheme, "~/.config/kitty/kshell-theme.conf")
        XCTAssertEqual(config.themeLauncher.nvimTheme, "~/.config/nvim/kshell-theme.lua")
        XCTAssertNil(try ShellConfig.parse(toml: "[theme_launcher]\n").themeLauncher.kittyTheme)
    }

    func testBordersFollowTheTheme() throws {
        let (dir, config) = try makeFixture()
        defer { try? FileManager.default.removeItem(at: dir) }
        try """
        #!/bin/bash
        options=(
        \tstyle=round
        \tactive_color=0xffebbcba
        \tinactive_color=0x4426233a
        )
        borders "${options[@]}"
        """.write(to: config.bordersConfig.url, atomically: true, encoding: .utf8)

        let theme = ThemeDefinition(name: "Neon", accent: "#FF2E97", highlight: "#00F0FF", dim: "#7A5C99")
        let result = ThemeApplier.apply(theme, config: config)
        XCTAssertTrue(result.changed.contains("borders"))
        let rc = try String(contentsOf: config.bordersConfig.url, encoding: .utf8)
        XCTAssertTrue(rc.contains("\tactive_color=\"gradient(top_left=0xffff2e97,bottom_right=0xff00f0ff)\""))
        XCTAssertTrue(rc.contains("\tinactive_color=0x447a5c99"))
        XCTAssertTrue(rc.contains("\tstyle=round"), "other lines untouched")
    }
}

private extension String {
    var url: URL { URL(fileURLWithPath: self) }
}

/// Chameleon's palette, read off pictures made here.
final class WallpaperPaletteTests: XCTestCase {
    /// A picture of blocks of colour, each a share of the width.
    private func picture(_ blocks: [(r: CGFloat, g: CGFloat, b: CGFloat, share: CGFloat)]) -> CGImage {
        let width = 200, height = 120
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var x: CGFloat = 0
        for block in blocks {
            context.setFillColor(red: block.r, green: block.g, blue: block.b, alpha: 1)
            let w = CGFloat(width) * block.share
            context.fill(CGRect(x: x, y: 0, width: w, height: CGFloat(height)))
            x += w
        }
        return context.makeImage()!
    }

    func testANightWithAnOrangeSunGivesAnOrangeAccentOnADarkGround() throws {
        // mostly navy night, a little orange sun
        let image = picture([(0.05, 0.07, 0.18, 0.85), (1.0, 0.55, 0.15, 0.15)])
        let palette = try XCTUnwrap(WallpaperColours.palette(for: image))
        XCTAssertFalse(palette.light)
        let accent = try XCTUnwrap(OKLab(hex: palette.accent))
        XCTAssertLessThan(abs(OKLab.hueStep(from: accent.hue, to: 60)), 30, "accent \(palette.accent) should be orange")
        let ground = try XCTUnwrap(OKLab(hex: palette.bg))
        XCTAssertLessThan(ground.L, 0.25)
        XCTAssertLessThan(abs(OKLab.hueStep(from: ground.hue, to: 265)), 40, "ground \(palette.bg) should lean navy")
        let text = try XCTUnwrap(OKLab(hex: palette.text))
        XCTAssertGreaterThan(text.L - ground.L, 0.6, "text must read on the ground")
        XCTAssertEqual(palette.ansi.count, 16)
    }

    func testALightPictureMakesALightScheme() throws {
        let image = picture([(0.96, 0.93, 0.86, 0.9), (0.6, 0.3, 0.2, 0.1)])
        let palette = try XCTUnwrap(WallpaperColours.palette(for: image))
        XCTAssertTrue(palette.light)
        XCTAssertGreaterThan(try XCTUnwrap(OKLab(hex: palette.bg)).L, 0.9)
        XCTAssertLessThan(try XCTUnwrap(OKLab(hex: palette.text)).L, 0.4)
    }

    func testAGreyPictureStillGetsAColourfulTerminal() throws {
        let image = picture([(0.2, 0.2, 0.2, 0.5), (0.5, 0.5, 0.5, 0.5)])
        let palette = try XCTUnwrap(WallpaperColours.palette(for: image))
        let hues = palette.ansi[1...6].compactMap { OKLab(hex: $0) }
        XCTAssertTrue(hues.allSatisfy { $0.chroma > 0.06 }, "red, green, … must stay colours: \(palette.ansi)")
    }

    func testTheKittyThemeHasAllSixteenColours() throws {
        let palette = try XCTUnwrap(WallpaperColours.palette(for: picture([(0.1, 0.1, 0.2, 1)])))
        let kitty = Chameleon.kitty(palette)
        for i in 0..<16 { XCTAssertTrue(kitty.contains("\ncolor\(i) #"), "color\(i)") }
        XCTAssertTrue(kitty.contains("\nbackground \(palette.bg.uppercased())"))
        let claude = Chameleon.claude(palette)
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(claude.utf8)))
    }

    func testTheVesktopAndHeliumThemesAreWellFormed() throws {
        let palette = try XCTUnwrap(WallpaperColours.palette(for: picture([(0.1, 0.1, 0.2, 1)])))
        let css = Chameleon.vesktop(palette)
        XCTAssertTrue(css.contains("@name Chameleon"))
        XCTAssertTrue(css.contains("--text-default: \(palette.text) !important;"))
        XCTAssertTrue(css.contains("--brand-500: \(palette.accent) !important;"))
        XCTAssertEqual(css.filter { $0 == "{" }.count, css.filter { $0 == "}" }.count)
        // with a backdrop, the window wears it under a veil of the ground
        let backed = Chameleon.vesktop(palette, backdrop: "AAAA")
        XCTAssertTrue(backed.contains("url(data:image/jpeg;base64,AAAA)"))
        XCTAssertTrue(backed.contains("--background-base-lowest: transparent !important;"))

        let manifest = Chameleon.helium(palette, now: Date(timeIntervalSince1970: 1_800_000_000))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(manifest.utf8)) as? [String: Any])
        // Chromium wants up to four dot-separated parts, each 0–65535
        let parts = try XCTUnwrap(json["version"] as? String).split(separator: ".").compactMap { Int($0) }
        XCTAssertEqual(parts.count, 3)
        XCTAssertTrue(parts.allSatisfy { (0...65535).contains($0) })
        let colours = try XCTUnwrap((json["theme"] as? [String: Any])?["colors"] as? [String: [Int]])
        XCTAssertNotNil(colours["toolbar"])
        XCTAssertNil((json["theme"] as? [String: Any])?["images"], "no pictures, no images block")

        let pictured = Chameleon.helium(palette, images: ["frame.png", "ntp.png"])
        let withImages = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(pictured.utf8)) as? [String: Any])
        let images = try XCTUnwrap((withImages["theme"] as? [String: Any])?["images"] as? [String: String])
        XCTAssertEqual(images["theme_frame"], "frame.png")
        XCTAssertEqual(images["theme_ntp_background"], "ntp.png")
    }

    func testOKLabRoundTrips() throws {
        for hex in ["#16122a", "#e9c46a", "#6ff2c2", "#ffffff", "#000000"] {
            XCTAssertEqual(try XCTUnwrap(OKLab(hex: hex)).hex, hex)
        }
    }
}
