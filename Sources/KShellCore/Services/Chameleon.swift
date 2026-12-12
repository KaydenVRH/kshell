import AppKit
import AVFoundation
import CoreImage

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
        writeVesktop(palette, source: source)
        writeHelium(palette, source: source)
    }

    // MARK: - Vesktop

    /// Vesktop's (Vencord's) themes folder. Vencord watches it and wears an
    /// enabled theme's new colours as soon as the file changes.
    static var vesktopThemes: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/vesktop/themes", isDirectory: true)
    }

    static func writeVesktop(_ palette: WallpaperPalette, source: URL) {
        guard FileManager.default.fileExists(atPath: vesktopThemes.path) else { return }
        try? vesktop(palette, backdrop: backdrop(of: source)).write(
            to: vesktopThemes.appendingPathComponent("chameleon.theme.css"), atomically: true, encoding: .utf8)
    }

    /// The wallpaper small and soft, as a base64 JPEG: what kitty shows
    /// through its blur, for an app that can't see the desktop behind it.
    static func backdrop(of url: URL) -> String? {
        guard let image = picture(url, width: 960, blur: 18) else { return nil }
        return NSBitmapImageRep(cgImage: image)
            .representation(using: .jpeg, properties: [.compressionFactor: 0.7])?.base64EncodedString()
    }

    /// The picture at `url` scaled to `width`, blurred by `blur` (0: sharp),
    /// with `veil` (a colour and how much of it) laid over, and cut to its
    /// top `height` points when given.
    static func picture(_ url: URL, width: CGFloat, blur: Double, veil: (String, Double)? = nil,
                        height: CGFloat? = nil) -> CGImage? {
        guard let source = CIImage(contentsOf: url), source.extent.width > 0 else { return nil }
        let scale = width / source.extent.width
        var image = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let extent = image.extent
        if blur > 0 { image = image.clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: extent) }
        if let (hex, amount) = veil {
            let c = rgb(hex)
            let colour = CIColor(red: c.0 / 255, green: c.1 / 255, blue: c.2 / 255, alpha: amount)
            image = CIImage(color: colour).cropped(to: extent).composited(over: image)
        }
        if let height {
            // Core Image counts from the bottom: the top strip is the last `height`
            image = image.cropped(to: CGRect(x: extent.minX, y: extent.maxY - height, width: extent.width, height: height))
        }
        return CIContext().createCGImage(image, from: image.extent)
    }

    static func png(_ image: CGImage?) -> Data? {
        image.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    /// The Discord theme: Discord's own colour tokens set from the palette,
    /// over the wallpaper. `backdrop` (see `backdrop(of:)`) fills the window
    /// under a tint of the ground, the way kitty sits over the desktop; every
    /// ground in Discord is then clear or nearly, since they stack (the chat
    /// sits on the frame, which sits on the app). Hover, selection and
    /// buttons take the accent; code blocks take the editor's colours.
    static func vesktop(_ p: WallpaperPalette, backdrop: String? = nil) -> String {
        let shade = p.light ? "#ffffff" : "#000000"
        func alpha(_ hex: String, _ o: Double) -> String {
            let c = rgb(hex)
            return "rgba(\(Int(c.0)), \(Int(c.1)), \(Int(c.2)), \(o))"
        }
        let a = p.ansi
        let (red, green, yellow, blue, cyan) = (a[1], a[2], a[3], a[4], a[6])
        // grounds: the window's own (below) carries the tint; on it the frame
        // and the chat are clear, the channel list a shade darker
        let frame = "transparent"
        let side = alpha(p.bgDark, 0.18)
        let chat = "transparent"
        // things that float over the app stay nearly solid, to read
        let raised = alpha(p.bgLight, 0.96)
        let raisedMore = alpha(mix(p.bgLight, p.text, 0.05), 0.97)
        let raisedMost = alpha(mix(p.bgLight, p.text, 0.1), 0.98)
        let field = alpha(p.bgDark, 0.55)
        let tint = { (o: Double) in alpha(p.accent, o) }
        let accentDeep = mix(p.accent, shade, 0.12), accentDeeper = mix(p.accent, shade, 0.24)
        let onAccent = p.light ? p.text : p.bgDark
        let vars: [(String, String)] = [
            // grounds
            ("app-frame-background", frame), ("app-frame-border", "transparent"),
            ("background-base-lowest", frame), ("background-base-lower", side), ("background-base-low", chat),
            ("background-tertiary", frame), ("background-secondary", side), ("background-secondary-alt", side),
            ("background-primary", chat), ("chat-background", "transparent"), ("chat-background-default", "transparent"),
            ("chat-border", alpha(p.text, 0.06)), ("channel-background-default", "transparent"),
            ("home-background", "transparent"), ("panel-bg", side), ("background-gradient-chat", "transparent"),
            ("background-surface-high", raised), ("background-surface-higher", raisedMore),
            ("background-surface-highest", raisedMost), ("background-floating", raised),
            ("background-nested-floating", raisedMore), ("modal-background", raised), ("modal-footer-background", raisedMore),
            ("card-background-default", alpha(p.bgLight, 0.5)), ("card-border-default", alpha(p.text, 0.06)),
            ("card-secondary-bg", alpha(p.bgLight, 0.35)), ("embed-background", alpha(p.bgLight, 0.5)),
            ("embed-background-alternate", alpha(p.bgLight, 0.65)), ("deprecated-card-bg", alpha(p.bgLight, 0.5)),
            ("user-profile-overlay-background", alpha(p.bgDark, 0.6)),
            ("input-background-default", field), ("input-background", field), ("channeltextarea-background", field),
            ("input-border-default", alpha(p.text, 0.08)), ("input-border-hover", alpha(p.text, 0.16)),
            ("input-border-active", p.accent), ("input-text-default", p.text), ("input-placeholder-text-default", p.comment),
            ("channel-text-area-placeholder", p.comment), ("input-icon-default", p.dim),
            ("background-accent", p.selection), ("background-code", alpha(p.bgDark, 0.6)),
            ("background-scrim", alpha(p.bgDark, 0.6)),
            // hover and selection, in the accent
            ("background-mod-muted", tint(0.05)), ("background-mod-subtle", tint(0.09)),
            ("background-mod-normal", tint(0.14)), ("background-mod-strong", tint(0.2)),
            ("background-modifier-hover", tint(0.09)), ("background-modifier-active", tint(0.14)),
            ("background-modifier-selected", tint(0.2)), ("background-modifier-accent", alpha(p.text, 0.08)),
            ("interactive-background-default", "transparent"), ("interactive-background-hover", tint(0.1)),
            ("interactive-background-active", tint(0.16)), ("interactive-background-selected", tint(0.2)),
            ("interactive-accent-background-default", tint(0.16)), ("interactive-accent-background-hover", tint(0.24)),
            ("interactive-accent-background-active", tint(0.3)), ("interactive-accent-background-selected", tint(0.3)),
            ("message-background-hover", alpha(p.text, 0.03)), ("background-message-hover", alpha(p.text, 0.03)),
            ("message-mentioned-background-default", alpha(p.highlight, 0.1)),
            ("message-mentioned-background-hover", alpha(p.highlight, 0.14)),
            ("background-mentioned", alpha(p.highlight, 0.1)), ("background-mentioned-hover", alpha(p.highlight, 0.14)),
            ("message-highlight-background-default", tint(0.1)), ("message-highlight-background-hover", tint(0.14)),
            ("mention-foreground", p.accent), ("mention-background", tint(0.2)),
            ("reaction-background-default", alpha(p.bgLight, 0.6)), ("reaction-background-hover", alpha(p.bgLight, 0.8)),
            ("reaction-background-reacted-default", tint(0.18)), ("reaction-background-reacted-hover", tint(0.24)),
            ("reaction-border-reacted-default", p.accent), ("reaction-text-reacted-default", p.accent),
            ("context-menu-backdrop-background", raised),
            // text and icons
            ("text-default", p.text), ("text-normal", p.text), ("text-strong", p.type), ("text-muted", p.dim),
            ("text-subtle", p.doc), ("text-link", p.mid), ("text-brand", p.accent), ("text-invert", p.bg),
            ("header-primary", p.type), ("header-secondary", p.dim), ("chat-text-muted", p.dim),
            ("text-feedback-critical", p.error), ("text-feedback-positive", green), ("text-feedback-warning", yellow),
            ("text-feedback-info", blue), ("text-danger", p.error), ("text-positive", green), ("text-warning", yellow),
            ("icon-default", p.dim), ("icon-strong", p.text), ("icon-muted", p.comment), ("icon-subtle", p.doc),
            ("icon-brand", p.accent), ("icon-link", p.mid), ("icon-feedback-critical", p.error),
            ("icon-feedback-positive", green), ("icon-feedback-warning", yellow), ("icon-feedback-info", blue),
            ("channels-default", p.dim), ("channel-icon", p.dim),
            ("interactive-text-default", p.dim), ("interactive-text-hover", p.text), ("interactive-text-active", p.type),
            ("interactive-icon-default", p.dim), ("interactive-icon-hover", p.text), ("interactive-icon-active", p.type),
            ("interactive-normal", p.dim), ("interactive-hover", p.text), ("interactive-active", p.type),
            ("interactive-muted", p.comment),
            // the accent
            ("brand-500", p.accent), ("brand-560", accentDeep), ("brand-600", accentDeeper),
            ("brand-360", mix(p.accent, p.text, 0.3)), ("brand-430", mix(p.accent, p.text, 0.15)),
            ("brand-experiment", p.accent), ("brand-experiment-560", accentDeep), ("background-brand", p.accent),
            ("control-brand-foreground", p.accent), ("control-brand-foreground-new", p.accent),
            ("control-primary-background-default", p.accent), ("control-primary-background-hover", accentDeep),
            ("control-primary-background-active", accentDeeper), ("control-primary-border-default", "transparent"),
            ("control-primary-text-default", onAccent), ("control-primary-text-hover", onAccent),
            ("control-primary-text-active", onAccent), ("control-primary-icon-default", onAccent),
            ("control-primary-icon-hover", onAccent), ("control-primary-icon-active", onAccent),
            ("control-secondary-background-default", alpha(p.bgLight, 0.7)),
            ("control-secondary-background-hover", alpha(mix(p.bgLight, p.text, 0.08), 0.8)),
            ("control-secondary-background-active", alpha(mix(p.bgLight, p.text, 0.12), 0.85)),
            ("control-secondary-text-default", p.text), ("control-secondary-icon-default", p.text),
            ("button-filled-brand-background", p.accent), ("button-filled-brand-background-hover", accentDeep),
            ("button-filled-brand-background-active", accentDeeper), ("button-filled-brand-text", onAccent),
            ("switch-background-selected-default", p.accent), ("switch-background-selected-hover", accentDeep),
            ("checkbox-background-selected-default", p.accent), ("checkbox-background-selected-hover", accentDeep),
            ("radio-background-selected-default", p.accent), ("slider-indicator-background", p.accent),
            ("progressbar-indicator-background", p.accent), ("border-focus", p.accent),
            ("badge-notification-background", p.error), ("badge-primary-background", p.accent),
            ("badge-primary-text", onAccent),
            // lines and scrollbars
            ("border-muted", alpha(p.text, 0.04)), ("border-subtle", alpha(p.text, 0.07)),
            ("border-normal", alpha(p.text, 0.12)), ("border-strong", alpha(p.text, 0.2)),
            ("scrollbar-thin-thumb", alpha(p.text, 0.15)), ("scrollbar-thin-track", "transparent"),
            ("scrollbar-auto-thumb", alpha(p.text, 0.15)), ("scrollbar-auto-track", "transparent"),
            ("scrollbar-auto-scrollbar-color-thumb", alpha(p.text, 0.15)),
            ("scrollbar-auto-scrollbar-color-track", "transparent"),
            // status and voice
            ("status-positive", green), ("status-warning", yellow), ("status-danger", p.error),
            ("icon-status-online", green), ("icon-status-idle", yellow), ("icon-status-dnd", red),
            ("text-voice-speaking", green), ("icon-voice-speaking", green),
            // code blocks, in the editor's colours
            ("text-code", p.text), ("text-code-keyword", p.keyword), ("text-code-string", p.string),
            ("text-code-number", p.number), ("text-code-comment", p.comment), ("text-code-title", p.function),
            ("text-code-type", p.kind), ("text-code-builtin", p.kind), ("text-code-property", p.property),
            ("text-code-attribute", p.property), ("text-code-variable", p.text), ("text-code-tag", p.keyword),
            ("text-code-operator", p.operator), ("text-code-escape", p.escape), ("text-code-regexp", p.escape),
            ("text-code-link", p.mid), ("text-code-section", p.accent), ("text-code-bullet", p.punct),
            ("text-code-decorator", p.special), ("text-code-namespace", p.label), ("text-code-error", p.error),
            ("text-code-addition", green), ("text-code-deletion", red),
            ("background-code-addition", alpha(green, 0.12)), ("background-code-deletion", alpha(red, 0.12)),
            ("textbox-markdown-syntax", p.comment), ("spoiler-hidden-background", p.bgLight),
            ("keyword-highlight-background", alpha(p.highlight, 0.25)),
        ]
        let rows = vars.map { "  --\($0.0): \($0.1) !important;" }.joined(separator: "\n")
        let veil = alpha(p.bg, p.light ? 0.6 : 0.55)
        let ground = backdrop.map { "linear-gradient(\(veil), \(veil)), url(data:image/jpeg;base64,\($0)) center / cover fixed" } ?? p.bg
        return """
        /**
         * @name Chameleon
         * @description The wallpaper's own colours. Written by kshell each time the theme is put on or the wallpaper changes under it.
         * @author kshell
         * @version 3.0.0
         */

        :root, .theme-dark, .theme-light, .theme-darker, .theme-midnight, .visual-refresh {
        \(rows)
        }

        html, body { background: \(p.bg) !important; }
        #app-mount { background: \(ground) !important; }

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

    static func writeHelium(_ palette: WallpaperPalette, source: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: "/Applications/Helium.app") else { return }
        try? fm.createDirectory(at: heliumTheme, withIntermediateDirectories: true)
        // the tab strip: the top of the wallpaper, soft, under the ground's veil;
        // the new tab page: the wallpaper itself
        let images = [
            ("frame.png", picture(source, width: 2560, blur: 24, veil: (palette.bg, 0.5), height: 160)),
            ("ntp.png", picture(source, width: 2560, blur: 0)),
        ]
        var have: [String] = []
        for (name, image) in images {
            let url = heliumTheme.appendingPathComponent(name)
            if let data = png(image), (try? data.write(to: url, options: .atomic)) != nil { have.append(name) }
            else { try? fm.removeItem(at: url) }
        }
        try? helium(palette, images: have).write(to: heliumTheme.appendingPathComponent("manifest.json"),
                                                 atomically: true, encoding: .utf8)
        // Chromium keeps the built theme beside the manifest and, at start,
        // wears that rather than reading the manifest again. Gone, it rebuilds.
        try? fm.removeItem(at: heliumTheme.appendingPathComponent("Cached Theme.pak"))
    }

    /// The theme extension's manifest. The version changes with every write,
    /// so Chromium sees a new theme each time.
    static func helium(_ p: WallpaperPalette, images: [String] = [], now: Date = Date()) -> String {
        func c(_ hex: String) -> String {
            let v = rgb(hex)
            return "[\(Int(v.0)), \(Int(v.1)), \(Int(v.2))]"
        }
        let shade = p.light ? "#ffffff" : "#000000"
        let frame = mix(mix(p.bgDark, shade, 0.2), p.accent, 0.06)
        // the toolbar (and the tab that's open, which wears its colour) leans to the accent
        let toolbar = mix(p.bg, p.accent, 0.1)
        let colours: [(String, String)] = [
            ("frame", c(frame)), ("frame_inactive", c(mix(frame, p.bg, 0.3))),
            ("frame_incognito", c(mix(frame, p.highlight, 0.12))),
            ("frame_incognito_inactive", c(mix(frame, p.highlight, 0.08))),
            ("background_tab", c(frame)), ("background_tab_inactive", c(mix(frame, p.bg, 0.3))),
            ("toolbar", c(toolbar)), ("toolbar_text", c(p.text)), ("toolbar_button_icon", c(p.dim)),
            ("tab_text", c(p.text)), ("tab_background_text", c(p.dim)),
            ("tab_background_text_inactive", c(p.comment)),
            ("bookmark_text", c(p.text)), ("button_background", "[0, 0, 0, 0]"),
            ("omnibox_background", c(mix(p.bgLight, p.accent, 0.08))), ("omnibox_text", c(p.text)),
            ("ntp_background", c(p.bg)), ("ntp_text", c(p.text)), ("ntp_link", c(p.accent)),
            ("ntp_header", c(p.accent)),
        ]
        let rows = colours.map { "      \"\($0.0)\": \($0.1)" }.joined(separator: ",\n")
        var pictures: [String] = []
        if images.contains("frame.png") {
            pictures += ["\"theme_frame\": \"frame.png\"", "\"theme_frame_inactive\": \"frame.png\""]
        }
        if images.contains("ntp.png") { pictures.append("\"theme_ntp_background\": \"ntp.png\"") }
        let imageBlock = pictures.isEmpty ? "" : """
            "images": {
              \(pictures.joined(separator: ",\n          "))
            },

        """
        let t = Int(now.timeIntervalSince1970)
        return """
        {
          "manifest_version": 3,
          "name": "Chameleon",
          "description": "The wallpaper's own colours, written by kshell.",
          "version": "1.\(t / 65536 % 65536).\(t % 65536)",
          "theme": {
        \(imageBlock)    "colors": {
        \(rows)
            },
            "properties": { "ntp_background_alignment": "center", "ntp_background_repeat": "no-repeat" }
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
