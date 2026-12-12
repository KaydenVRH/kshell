import AppKit
import AVFoundation

/// Chameleon: the theme that has no colours of its own. It reads whatever is
/// on the desktop and builds a scheme from it — kitty, neovim, Claude Code,
/// tmux, the window borders, kshell — and when the wallpaper changes while it
/// is worn, everything follows.
///
/// A theme opts in with `from_wallpaper = true`. What it writes:
/// - `~/.config/kshell/chameleon.json`: the palette and the picture it came
///   from, which the neovim colorscheme (`chameleon.lua`), ked, yt-tui and
///   recall read, and watch;
/// - `chameleon.conf` beside kitty.conf;
/// - `~/.claude/themes/chameleon.json`;
/// - Vesktop's `themes/chameleon.theme.css`, worn at once when enabled;
/// - a Chromium theme extension for Helium, worn on its next start.
public enum Chameleon {
    /// The palette and where it came from, as saved.
    public struct State: Codable {
        public var source: String
        public var palette: WallpaperPalette
    }

    public static var stateFile: URL { KShellPaths.configDirectory.appendingPathComponent("chameleon.json") }

    /// What was last built, if anything.
    public static func saved() -> State? {
        guard let data = try? Data(contentsOf: stateFile) else { return nil }
        return try? JSONDecoder().decode(State.self, from: data)
    }

    /// The theme with this wallpaper's colours filled in, its files written —
    /// ready for `ThemeApplier` to put everywhere. `picture` is the wallpaper
    /// to read; by default the one on the desktop now.
    public static func prepare(_ theme: ThemeDefinition, config: ThemeLauncherConfig, picture: URL? = nil) -> ThemeDefinition? {
        guard let source = picture ?? currentWallpaper(config: config),
              let palette = WallpaperColours.palette(for: source) else { return nil }
        write(palette, source: source, config: config)

        var dressed = theme
        dressed.accent = palette.accent.uppercased()
        dressed.highlight = palette.highlight.uppercased()
        dressed.foreground = palette.text.uppercased()
        dressed.dim = palette.dim.uppercased()
        dressed.mid = palette.mid.uppercased()
        dressed.background = palette.glass.uppercased()
        dressed.kitty = dressed.kitty ?? "chameleon.conf"
        dressed.nvim = dressed.nvim ?? "chameleon"
        dressed.claude = dressed.claude ?? "chameleon"
        // a light picture makes a light scheme; dark text needs kitty nearly opaque
        if palette.light { dressed.opacity = max(dressed.opacity ?? 0.9, 0.9) }
        dressed.effects = dressed.effects ?? "calm"
        return dressed
    }

    /// The theme as its card in the picker should show it: last time's
    /// colours and the picture they came from.
    public static func dressedForPicker(_ theme: ThemeDefinition) -> ThemeDefinition {
        guard theme.fromWallpaper, let state = saved() else { return theme }
        var dressed = theme
        dressed.wallpaper = state.source
        dressed.accent = state.palette.accent
        dressed.highlight = state.palette.highlight
        dressed.foreground = state.palette.text
        dressed.dim = state.palette.dim
        dressed.mid = state.palette.mid
        dressed.background = state.palette.glass
        return dressed
    }

    /// The wallpaper changed: when a Chameleon theme is worn, build it again
    /// from `picture` and put it everywhere. True when it did.
    @discardableResult
    public static func follow(_ picture: URL, wearing name: String?, config: ThemeLauncherConfig) -> Bool {
        guard let theme = config.themes.first(where: { $0.fromWallpaper && $0.name == name }) else { return false }
        _ = ThemeApplier.apply(theme, config: config, picture: picture)
        return true
    }

    // MARK: - what is on the desktop

    /// A picture of the wallpaper as it is now: the still on the desktop, or,
    /// while lwp is drawing, a still of what it draws.
    public static func currentWallpaper(config: ThemeLauncherConfig) -> URL? {
        let status = Shell.capture("lwp status", timeout: 3)
        if status.contains("running"), let line = status.components(separatedBy: "\n").first(where: { $0.contains("video:") }) {
            let what = line.components(separatedBy: "video:").last?.trimmingCharacters(in: .whitespaces) ?? ""
            if what.hasPrefix("builtin:") {
                let shader = what.dropFirst("builtin:".count).trimmingCharacters(in: .whitespaces)
                if let still = still(forShader: shader, config: config) { return still }
            } else if !what.isEmpty, let frame = frame(ofVideo: URL(fileURLWithPath: what)) {
                return frame
            }
        }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        return NSWorkspace.shared.desktopImageURL(for: screen)
    }

    /// A still of one of lwp's shaders: the theme picture that goes with it,
    /// a picture named after it, or one lwp renders.
    static func still(forShader shader: String, config: ThemeLauncherConfig) -> URL? {
        let fm = FileManager.default
        if let theme = config.themes.first(where: { $0.shader == shader }), let path = theme.wallpaper {
            let url = KShellPaths.resolve(path)
            if fm.fileExists(atPath: url.path) { return url }
        }
        for directory in wallpaperDirectories() {
            for ext in ["png", "jpg", "jpeg"] {
                let url = directory.appendingPathComponent("\(shader).\(ext)")
                if fm.fileExists(atPath: url.path) { return url }
            }
        }
        let out = cache.appendingPathComponent("\(shader).bmp")
        if fm.fileExists(atPath: out.path) { return out }
        _ = Shell.capture("lwp shader-check --builtin \(Shell.quote(shader)) --size 1470x956 --time 30 --out \(Shell.quote(out.path))",
                          timeout: 20)
        return fm.fileExists(atPath: out.path) ? out : nil
    }

    /// A frame a second into a video, saved as a PNG.
    static func frame(ofVideo url: URL) -> URL? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        guard let image = try? generator.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: nil) else {
            return nil
        }
        let out = cache.appendingPathComponent(url.deletingPathExtension().lastPathComponent + "-frame.png")
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .png, properties: [:]), (try? data.write(to: out)) != nil else { return nil }
        return out
    }

    static var cache: URL {
        let url = KShellPaths.cacheDirectory.appendingPathComponent("chameleon", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func wallpaperDirectories() -> [URL] {
        ConfigLoader().config.wallpaperDirectories.map { KShellPaths.resolve($0) }
    }

    // MARK: - writing the files

    static func write(_ palette: WallpaperPalette, source: URL, config: ThemeLauncherConfig) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(State(source: source.path, palette: palette)) {
            try? data.write(to: stateFile, options: .atomic)
        }
        let kittyDir = KShellPaths.resolve(config.kittyConfig).deletingLastPathComponent()
        try? kitty(palette).write(to: kittyDir.appendingPathComponent("chameleon.conf"), atomically: true, encoding: .utf8)
        let claudeThemes = KShellPaths.resolve(config.claudeSettings).deletingLastPathComponent()
            .appendingPathComponent("themes", isDirectory: true)
        if FileManager.default.fileExists(atPath: claudeThemes.path) {
            try? claude(palette).write(to: claudeThemes.appendingPathComponent("chameleon.json"), atomically: true, encoding: .utf8)
        }
        writeVesktop(palette)
        writeHelium(palette)
    }

    // MARK: - Vesktop

    /// Vesktop's (Vencord's) themes folder. Vencord watches it and wears an
    /// enabled theme's new colours as soon as the file changes.
    static var vesktopThemes: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/vesktop/themes", isDirectory: true)
    }

    static func writeVesktop(_ palette: WallpaperPalette) {
        guard FileManager.default.fileExists(atPath: vesktopThemes.path) else { return }
        try? vesktop(palette).write(to: vesktopThemes.appendingPathComponent("chameleon.theme.css"),
                                    atomically: true, encoding: .utf8)
    }

    /// The Discord theme: Discord's own colour variables, the old names and
    /// the visual refresh's both, set from the palette. Ground darkest at the
    /// server rail, then the channel list, then the chat; popouts a step up.
    static func vesktop(_ p: WallpaperPalette) -> String {
        let shade = p.light ? "#ffffff" : "#000000"
        let rail = mix(p.bgDark, shade, 0.3)
        let side = p.bgDark
        let chat = p.bg
        let raised = p.bgLight
        let raisedMore = mix(p.bgLight, p.text, 0.05)
        let a = p.ansi
        let (green, yellow) = (a[2], a[3])
        func alpha(_ hex: String, _ o: Double) -> String {
            let c = rgb(hex)
            return "rgba(\(Int(c.0)), \(Int(c.1)), \(Int(c.2)), \(o))"
        }
        let hover = alpha(p.text, 0.06), active = alpha(p.text, 0.10), strong = alpha(p.text, 0.16)
        let accentDeep = mix(p.accent, shade, 0.12), accentDeeper = mix(p.accent, shade, 0.24)
        let onAccent = p.light ? p.text : p.bgDark
        let vars: [(String, String)] = [
            // grounds, the old names
            ("background-primary", chat), ("background-secondary", side),
            ("background-secondary-alt", mix(side, chat, 0.5)), ("background-tertiary", rail),
            ("background-accent", p.selection), ("background-floating", raised),
            ("background-nested-floating", raisedMore), ("background-mobile-primary", chat),
            ("background-mobile-secondary", side), ("channeltextarea-background", raised),
            ("modal-background", raised), ("modal-footer-background", side), ("input-background", rail),
            ("deprecated-card-bg", raised), ("deprecated-card-editable-bg", raised),
            ("background-modifier-hover", hover), ("background-modifier-active", active),
            ("background-modifier-selected", strong), ("background-modifier-accent", alpha(p.text, 0.08)),
            ("home-background", chat), ("activity-card-background", raised),
            // grounds, the visual refresh's
            ("app-frame-background", rail), ("background-base-lowest", rail), ("background-base-lower", side),
            ("background-base-low", chat), ("background-surface-high", raised),
            ("background-surface-higher", raisedMore), ("background-surface-highest", mix(p.bgLight, p.text, 0.1)),
            ("chat-background-default", chat), ("chat-input-container-background", chat),
            ("bg-base-primary", chat), ("bg-base-secondary", side), ("bg-base-tertiary", rail),
            ("bg-surface-raised", raised), ("bg-surface-overlay", raised), ("bg-surface-overlay-tmp", raised),
            ("background-mod-subtle", hover), ("background-mod-normal", active), ("background-mod-strong", strong),
            ("bg-mod-faint", hover), ("bg-mod-subtle", active), ("bg-mod-strong", strong),
            ("background-mentioned", alpha(p.highlight, 0.10)), ("background-mentioned-hover", alpha(p.highlight, 0.14)),
            ("background-message-hover", alpha(p.text, 0.03)),
            // text and icons
            ("text-normal", p.text), ("text-default", p.text), ("text-strong", p.type), ("text-primary", p.text),
            ("text-secondary", p.dim), ("text-muted", p.dim), ("text-tertiary", p.comment),
            ("header-primary", p.type), ("header-secondary", p.dim),
            ("channels-default", p.dim), ("channel-icon", p.dim), ("icon-default", p.dim), ("icon-muted", p.comment),
            ("interactive-normal", p.dim), ("interactive-hover", p.text), ("interactive-active", p.type),
            ("interactive-muted", p.comment), ("text-link", p.mid), ("text-brand", p.accent),
            ("text-positive", green), ("text-warning", yellow), ("text-danger", p.error),
            ("status-positive", green), ("status-warning", yellow), ("status-danger", p.error),
            ("mention-foreground", p.accent), ("mention-background", alpha(p.accent, 0.18)),
            // the accent
            ("brand-500", p.accent), ("brand-560", accentDeep), ("brand-600", accentDeeper),
            ("brand-360", mix(p.accent, p.text, 0.3)), ("brand-430", mix(p.accent, p.text, 0.15)),
            ("brand-experiment", p.accent), ("brand-experiment-560", accentDeep), ("brand-experiment-600", accentDeeper),
            ("control-brand-foreground", p.accent), ("control-brand-foreground-new", p.accent),
            ("button-filled-brand-background", p.accent), ("button-filled-brand-background-hover", accentDeep),
            ("button-filled-brand-background-active", accentDeeper), ("button-filled-brand-text", onAccent),
            ("button-filled-brand-text-hover", onAccent),
            // lines and scrollbars
            ("border-faint", alpha(p.text, 0.04)), ("border-subtle", alpha(p.text, 0.08)),
            ("border-normal", alpha(p.text, 0.12)), ("border-strong", alpha(p.text, 0.2)),
            ("scrollbar-thin-thumb", p.selection), ("scrollbar-thin-track", "transparent"),
            ("scrollbar-auto-thumb", p.selection), ("scrollbar-auto-track", "transparent"),
            ("scrollbar-auto-scrollbar-color-thumb", p.selection), ("scrollbar-auto-scrollbar-color-track", "transparent"),
        ]
        let rows = vars.map { "  --\($0.0): \($0.1) !important;" }.joined(separator: "\n")
        return """
        /**
         * @name Chameleon
         * @description The wallpaper's own colours. Written by kshell each time the theme is put on or the wallpaper changes under it.
         * @author kshell
         * @version 1.0.0
         */

        :root, .theme-dark, .theme-light, .theme-darker, .theme-midnight, .visual-refresh {
        \(rows)
        }

        ::selection { background: \(alpha(p.accent, 0.35)); }

        """
    }

    // MARK: - Helium

    /// Helium's theme: an unpacked Chromium theme extension, loaded once from
    /// here (helium://extensions → Load unpacked). Chromium can't change a
    /// theme's colours while it runs; Helium wears new ones on its next start,
    /// or when the theme is reloaded on the extensions page.
    public static var heliumTheme: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/kshell/chameleon-helium", isDirectory: true)
    }

    static func writeHelium(_ palette: WallpaperPalette) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: "/Applications/Helium.app") else { return }
        try? fm.createDirectory(at: heliumTheme, withIntermediateDirectories: true)
        try? helium(palette).write(to: heliumTheme.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        // Chromium keeps the built theme beside the manifest and, at start,
        // wears that rather than reading the manifest again. Gone, it rebuilds.
        try? fm.removeItem(at: heliumTheme.appendingPathComponent("Cached Theme.pak"))
    }

    /// The theme extension's manifest. The version changes with every write,
    /// so Chromium sees a new theme each time.
    static func helium(_ p: WallpaperPalette, now: Date = Date()) -> String {
        func c(_ hex: String) -> String {
            let v = rgb(hex)
            return "[\(Int(v.0)), \(Int(v.1)), \(Int(v.2))]"
        }
        let shade = p.light ? "#ffffff" : "#000000"
        let frame = mix(p.bgDark, shade, 0.2)
        let colours: [(String, String)] = [
            ("frame", c(frame)), ("frame_inactive", c(mix(frame, p.bg, 0.3))),
            ("frame_incognito", c(mix(frame, p.highlight, 0.12))),
            ("frame_incognito_inactive", c(mix(frame, p.highlight, 0.08))),
            ("background_tab", c(frame)), ("background_tab_inactive", c(mix(frame, p.bg, 0.3))),
            ("toolbar", c(p.bg)), ("toolbar_text", c(p.text)), ("toolbar_button_icon", c(p.dim)),
            ("tab_text", c(p.text)), ("tab_background_text", c(p.dim)),
            ("tab_background_text_inactive", c(p.comment)),
            ("bookmark_text", c(p.text)), ("button_background", "[0, 0, 0, 0]"),
            ("omnibox_background", c(p.bgLight)), ("omnibox_text", c(p.text)),
            ("ntp_background", c(p.bg)), ("ntp_text", c(p.text)), ("ntp_link", c(p.accent)),
            ("ntp_header", c(p.accent)),
        ]
        let rows = colours.map { "      \"\($0.0)\": \($0.1)" }.joined(separator: ",\n")
        let t = Int(now.timeIntervalSince1970)
        return """
        {
          "manifest_version": 3,
          "name": "Chameleon",
          "description": "The wallpaper's own colours, written by kshell.",
          "version": "1.\(t / 65536 % 65536).\(t % 65536)",
          "theme": {
            "colors": {
        \(rows)
            },
            "properties": { "ntp_background_alignment": "bottom" }
          }
        }

        """
    }

    /// A `#rrggbb` colour's red, green and blue, 0–255.
    static func rgb(_ hex: String) -> (Double, Double, Double) {
        let v = UInt32(hex.dropFirst().prefix(6), radix: 16) ?? 0
        return (Double(v >> 16 & 0xff), Double(v >> 8 & 0xff), Double(v & 0xff))
    }

    /// `a` moved a share `t` of the way to `b`.
    static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        let x = rgb(a), y = rgb(b)
        let m = { (p: Double, q: Double) in Int((p + (q - p) * t).rounded()) }
        return String(format: "#%02x%02x%02x", m(x.0, y.0), m(x.1, y.1), m(x.2, y.2))
    }

    /// The kitty theme, laid out like the calm themes' (scripts/calm-themes.py).
    static func kitty(_ p: WallpaperPalette) -> String {
        let u: (String) -> String = { $0.uppercased() }
        let names = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
        let basic = names.enumerated().map { i, name in
            "#: \(name)\ncolor\(i) \(u(p.ansi[i]))\ncolor\(i + 8) \(u(p.ansi[i + 8]))"
        }.joined(separator: "\n\n")
        return """
        # vim:ft=kitty

        ## name: Chameleon
        ## author: kshell
        ## blurb: Chameleon — the wallpaper's own colours. Written by kshell each
        ##        time the theme is put on or the wallpaper changes under it.

        foreground \(u(p.text))
        background \(u(p.bg))
        selection_foreground \(u(p.text))
        selection_background \(u(p.selection))

        cursor \(u(p.accent))
        cursor_text_color \(u(p.bg))

        url_color \(u(p.highlight))

        active_border_color \(u(p.accent))
        inactive_border_color \(u(p.bgLight))
        bell_border_color \(u(p.highlight))
        visual_bell_color none

        wayland_titlebar_color system
        macos_titlebar_color system

        active_tab_foreground \(u(p.bg))
        active_tab_background \(u(p.accent))
        inactive_tab_foreground \(u(p.dim))
        inactive_tab_background \(u(p.bgDark))
        tab_bar_background none
        tab_bar_margin_color none

        mark1_foreground \(u(p.bg))
        mark1_background \(u(p.accent))
        mark2_foreground \(u(p.bg))
        mark2_background \(u(p.highlight))
        mark3_foreground \(u(p.bg))
        mark3_background \(u(p.mid))

        \(basic)

        """
    }

    /// The Claude Code theme, mapped the way the calm themes' are.
    static func claude(_ p: WallpaperPalette) -> String {
        let shimmer: (String) -> String = { mix($0, p.light ? "#000000" : "#ffffff", 0.25) }
        let towardText: (Double) -> String = { mix(p.bg, p.text, $0) }
        let a = p.ansi
        let (red, green, yellow, blue, magenta, cyan) = (a[1], a[2], a[3], a[4], a[5], a[6])
        let o: [(String, String)] = [
            ("claude", p.accent), ("claudeShimmer", shimmer(p.accent)),
            ("clawd_body", p.accent), ("clawd_background", p.bg), ("briefLabelClaude", p.accent),
            ("autoAccept", p.mid), ("autoAcceptShimmer", shimmer(p.mid)),
            ("skill", p.highlight), ("merged", p.kind), ("effortUltra", p.highlight), ("bashBorder", p.highlight),
            ("claudeBlue_FOR_SYSTEM_SPINNER", p.accent), ("claudeBlueShimmer_FOR_SYSTEM_SPINNER", shimmer(p.accent)),
            ("permission", p.highlight), ("permissionShimmer", shimmer(p.highlight)),
            ("suggestion", p.accent), ("remember", p.mid), ("planMode", cyan), ("ide", p.dim),
            ("briefLabelYou", p.highlight),
            ("promptBorder", towardText(0.25)), ("promptBorderShimmer", towardText(0.45)),
            ("text", p.text), ("inverseText", p.bg),
            ("inactive", p.dim), ("inactiveShimmer", towardText(0.7)),
            ("subtle", p.selection), ("background", p.dim),
            ("success", green), ("error", p.error), ("warning", yellow), ("warningShimmer", shimmer(yellow)),
            ("diffAdded", mix(p.bg, green, 0.18)), ("diffRemoved", mix(p.bg, red, 0.18)),
            ("diffAddedDimmed", mix(p.bg, green, 0.1)), ("diffRemovedDimmed", mix(p.bg, red, 0.1)),
            ("diffAddedWord", mix(p.bg, green, 0.42)), ("diffRemovedWord", mix(p.bg, red, 0.42)),
            ("userMessageBackground", p.bgLight), ("userMessageBackgroundHover", mix(p.bgLight, p.text, 0.06)),
            ("composerSidebarBackground", p.bgDark), ("selectionBg", p.selection),
            ("bashMessageBackgroundColor", mix(p.bgLight, p.highlight, 0.05)),
            ("memoryBackgroundColor", p.bgLight),
            ("rate_limit_fill", p.accent), ("rate_limit_empty", p.selection),
            ("fastMode", p.highlight), ("fastModeShimmer", shimmer(p.highlight)),
            ("red_FOR_SUBAGENTS_ONLY", red), ("blue_FOR_SUBAGENTS_ONLY", blue), ("green_FOR_SUBAGENTS_ONLY", green),
            ("yellow_FOR_SUBAGENTS_ONLY", yellow), ("purple_FOR_SUBAGENTS_ONLY", magenta),
            ("orange_FOR_SUBAGENTS_ONLY", p.highlight), ("pink_FOR_SUBAGENTS_ONLY", p.mid),
            ("cyan_FOR_SUBAGENTS_ONLY", cyan),
        ]
        let css: (String) -> String = { let c = rgb($0); return "rgb(\(Int(c.0)),\(Int(c.1)),\(Int(c.2)))" }
        let rows = o.map { "    \"\($0.0)\": \"\(css($0.1))\"" }.joined(separator: ",\n")
        return """
        {
          "name": "Chameleon",
          "base": "\(p.light ? "light" : "dark")",
          "overrides": {
        \(rows)
          }
        }

        """
    }
}
