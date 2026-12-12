import AppKit
import SwiftUI

/// Applies a theme across the user's tools: kitty, neovim, kshell itself and the
/// desktop wallpaper.
///
/// Each target is a targeted line rewrite, so the config files keep their
/// comments and layout — only the theme values change.
public enum ThemeApplier {
    /// What applying a theme does to the running desktop rather than to its
    /// files: starting and stopping lwp, recolouring borders, the desktop
    /// picture. Tests record it instead — done for real, every test run
    /// stopped the user's live wallpaper.
    public static var desktop = Desktop()

    public struct Desktop {
        public var run: (String) -> Void = { Shell.run($0) }
        public var setPicture: (URL) -> Void = { url in
            for screen in NSScreen.screens {
                try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
            }
        }
        public init() {}
    }

    public struct Result {
        public var changed: [String] = []
        public var failed: [String] = []
        public init() {}
    }

    /// `picture`: for a Chameleon theme, the wallpaper to take the colours
    /// from, when it isn't the one on the desktop yet.
    public static func apply(_ theme: ThemeDefinition, config: ThemeLauncherConfig, picture: URL? = nil) -> Result {
        var result = Result()
        var theme = theme
        if theme.fromWallpaper {
            guard let dressed = Chameleon.prepare(theme, config: config, picture: picture) else {
                result.failed.append("wallpaper colours")
                return result
            }
            theme = dressed
            result.changed.append("colours from the wallpaper")
        }

        if let kitty = theme.kitty, !kitty.isEmpty {
            let applied = config.kittyTheme.map { writeKittyTheme(kitty, theme: theme, config: config, to: KShellPaths.resolve($0)) }
                ?? applyKitty(kitty, theme: theme, config: config, path: KShellPaths.resolve(config.kittyConfig))
            if applied {
                result.changed.append("kitty")
                reloadKitty()
            } else {
                result.failed.append("kitty")
            }
        }

        if config.tmuxTheme == nil {
            // Not set up: nothing to do, and nothing failed.
        } else if applyTmux(theme, script: config.tmuxTheme ?? "") {
            result.changed.append("tmux")
        } else {
            result.failed.append("tmux")
        }

        if let nvim = theme.nvim, !nvim.isEmpty {
            let applied = config.nvimTheme.map { writeNvimTheme(nvim, palette: theme, to: KShellPaths.resolve($0)) }
                ?? setNvimTheme(nvim, palette: theme, path: KShellPaths.resolve(config.nvimInit))
            if applied {
                result.changed.append("nvim")
            } else {
                result.failed.append("nvim")
            }
        }

        if setClaudeTheme(theme.claude, path: KShellPaths.resolve(config.claudeSettings)) {
            result.changed.append("claude")
        }

        if setShellThemeSection(theme, path: KShellPaths.resolve(config.shellConfig)) {
            result.changed.append("kshell")
        } else {
            result.failed.append("kshell")
        }

        if applyBorders(theme, path: KShellPaths.resolve(config.bordersConfig)) { result.changed.append("borders") }

        // Chameleon wears the wallpaper it finds: it is left as it is.
        if theme.fromWallpaper { return result }

        if let wallpaper = theme.wallpaper, !wallpaper.isEmpty {
            let url = KShellPaths.resolve(wallpaper)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
               !isDirectory.boolValue {
                setWallpaper(url)
                result.changed.append("wallpaper")
            }
        }

        // A shader wallpaper replaces the desktop entirely — no video file, the
        // GPU draws it every frame.
        if let shader = theme.shader, !shader.isEmpty {
            desktop.run("lwp set-builtin \(shader)")
            result.changed.append("shader wallpaper")
        } else if let live = theme.liveWallpaper, !live.isEmpty,
           FileManager.default.fileExists(atPath: KShellPaths.resolve(live).path) {
            setWallpaper(KShellPaths.resolve(live))
            result.changed.append("live wallpaper")
        } else {
            desktop.run("lwp stop")
        }

        return result
    }

    // MARK: - window borders

    /// JankyBorders, when it's set up: the focused window's outline runs from
    /// the theme's accent to its highlight, the others take its dim colour.
    /// The running instance is updated in place (`borders` with arguments
    /// talks to it), and `bordersrc` is rewritten so the next start matches.
    /// Nothing happens without a `bordersrc`.
    private static func applyBorders(_ theme: ThemeDefinition, path rc: URL) -> Bool {
        guard var text = try? String(contentsOf: rc, encoding: .utf8),
              let accent = argb(theme.accent, alpha: 0xff) else { return false }
        let highlight = argb(theme.highlight, alpha: 0xff) ?? accent
        let active = accent == highlight ? accent : "gradient(top_left=\(accent),bottom_right=\(highlight))"
        let inactive = argb(theme.dim, alpha: 0x44) ?? "0x44494949"

        // bordersrc is a bash array of key=value words.
        for (key, value) in [("active_color", "\"\(active)\""), ("inactive_color", inactive)] {
            let lines = text.components(separatedBy: "\n").map { line -> String in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix(key + "=") else { return line }
                let indent = line.prefix { $0 == " " || $0 == "\t" }
                return indent + key + "=" + value
            }
            text = lines.joined(separator: "\n")
        }
        try? text.write(to: rc, atomically: true, encoding: .utf8)

        if !Shell.capture("pgrep -x borders", timeout: 2).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            desktop.run("borders active_color=\(Shell.quote(active)) inactive_color=\(inactive)")
        }
        return true
    }

    /// `#RRGGBB` (or `#RRGGBBAA`) as JankyBorders' `0xAARRGGBB`.
    private static func argb(_ hex: String?, alpha: UInt8) -> String? {
        guard var digits = hex?.trimmingCharacters(in: .whitespaces) else { return nil }
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count >= 6, UInt32(digits.prefix(6), radix: 16) != nil else { return nil }
        return String(format: "0x%02x", alpha) + digits.prefix(6).lowercased()
    }

    // MARK: - tmux

    /// Rewrite `~/.config/tmux/theme.conf` from the palette and reload tmux.
    ///
    /// tmux cannot read kshell's config, so a script outside it owns the
    /// mapping (`[theme_launcher] tmux_theme`) — one a shell-side theme
    /// switcher can call too, so the two cannot drift apart. A configured
    /// script that is missing is reported as a failure rather than silently
    /// skipped, so the panel says which targets it did not reach.
    private static func applyTmux(_ theme: ThemeDefinition, script path: String) -> Bool {
        let script = KShellPaths.resolve(path)
        guard FileManager.default.isExecutableFile(atPath: script.path) else { return false }

        let palette = [
            theme.name,
            theme.accent, theme.highlight, theme.foreground,
            theme.dim, theme.mid, theme.background,
        ].map { $0 ?? "" }

        let command = ([script.path] + palette.map(Shell.quote)).joined(separator: " ")
        return Shell.capture(command, timeout: 10).contains("theme.conf written")
    }

    // MARK: - kitty

    /// Point kitty's `include` line (inside the theme block, when present) at a
    /// different theme file, and set that theme's glass.
    private static func applyKitty(
        _ themeFile: String,
        theme: ThemeDefinition,
        config: ThemeLauncherConfig,
        path: URL
    ) -> Bool {
        guard var lines = readLines(path) else { return false }
        guard setKittyInclude(themeFile, lines: &lines) else { return false }

        if let opacity = theme.opacity ?? config.opacity {
            setKittyValue("background_opacity", formatted(opacity), lines: &lines)
        }
        if let blur = theme.blur ?? config.blur {
            setKittyValue("background_blur", formatted(blur), lines: &lines)
        }
        return writeLines(lines, to: path)
    }

    private static func setKittyInclude(_ theme: String, lines: inout [String]) -> Bool {
        var searchFrom = 0
        if let marker = lines.firstIndex(where: { $0.contains("BEGIN_KITTY_THEME") }) {
            searchFrom = marker + 1
        }
        guard searchFrom <= lines.count else { return false }

        let isInclude: (String) -> Bool = {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("include ")
        }
        guard let index = lines[searchFrom...].firstIndex(where: isInclude) else {
            // No theme include yet: add one where the theme block starts, or
            // at the top, so the rest of kitty.conf can still override it.
            lines.insert("include \(theme)", at: searchFrom)
            return true
        }

        lines[index] = "include \(theme)"
        return true
    }

    /// Set `key value` in place, or append it when kitty.conf doesn't have it.
    private static func setKittyValue(_ key: String, _ value: String, lines: inout [String]) {
        let matches: (String) -> Bool = {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix(key + " ")
        }
        if let index = lines.firstIndex(where: matches) {
            lines[index] = "\(key) \(value)"
        } else {
            lines.append("\(key) \(value)")
        }
    }

    /// `[theme_launcher] kitty_theme`: the theme's include and glass, in a
    /// file of their own that kitty.conf includes. The whole file is kshell's,
    /// so it is written fresh rather than edited.
    private static func writeKittyTheme(
        _ themeFile: String,
        theme: ThemeDefinition,
        config: ThemeLauncherConfig,
        to path: URL
    ) -> Bool {
        var lines = [
            "# Written by kshell when a theme goes on: its colours and its glass.",
            "# Don't edit it: kitty.conf includes it, and the next theme replaces it.",
            "include \(themeFile)",
        ]
        if let opacity = theme.opacity ?? config.opacity { lines.append("background_opacity \(formatted(opacity))") }
        if let blur = theme.blur ?? config.blur { lines.append("background_blur \(formatted(blur))") }
        lines.append("")
        return writeLines(lines, to: path)
    }

    /// `0.45` stays a fraction; `40.0` prints as `40`.
    private static func formatted(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    /// kitty reloads its config on SIGUSR1.
    private static func reloadKitty() {
        for pid in Shell.capture("pgrep -x kitty").components(separatedBy: .newlines) {
            guard let pid = Int32(pid.trimmingCharacters(in: .whitespaces)) else { continue }
            kill(pid, SIGUSR1)
        }
    }

    // MARK: - neovim

    /// Rewrite `vim.cmd.colorscheme(...)` and the lualine palette table.
    // MARK: - Claude Code

    /// Claude Code's `theme` setting: the theme's custom Claude theme, or back
    /// to `auto` when it has none and a custom one was set — a theme without
    /// its own Claude look shouldn't leave the last flagship's behind. Any
    /// other setting the user picked is left alone. Only the one value is
    /// rewritten, so the rest of settings.json keeps its layout. New sessions
    /// pick it up; a running one with `/theme`.
    private static func setClaudeTheme(_ name: String?, path: URL) -> Bool {
        guard let text = try? String(contentsOf: path, encoding: .utf8),
              let pattern = try? NSRegularExpression(pattern: #""theme"\s*:\s*"([^"]*)""#),
              let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return false }
        let current = String(text[range])
        let wanted: String
        if let name, !name.isEmpty {
            wanted = "custom:" + name
        } else if current.hasPrefix("custom:") {
            wanted = "auto"
        } else {
            return false
        }
        guard wanted != current else { return true }
        var updated = text
        updated.replaceSubrange(range, with: wanted)
        return (try? updated.write(to: path, atomically: true, encoding: .utf8)) != nil
    }

    private static func setNvimTheme(_ name: String, palette: ThemeDefinition, path: URL) -> Bool {
        guard var lines = readLines(path) else { return false }
        var touched = false
        var inPalette = false

        for index in lines.indices {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("local c = {") {
                inPalette = true
                continue
            }
            if inPalette {
                if trimmed.hasPrefix("}") {
                    inPalette = false
                    continue
                }
                let values = [
                    ("fg", palette.foreground),
                    ("dim", palette.dim),
                    ("accent", palette.accent),
                    ("mid", palette.mid),
                ]
                for (key, value) in values {
                    guard let value, let updated = replacingValue(of: key, with: value, in: line) else { continue }
                    lines[index] = updated
                    touched = true
                }
                continue
            }

            if trimmed.hasPrefix("vim.cmd.colorscheme(") {
                lines[index] = "vim.cmd.colorscheme(\"\(name)\")"
                touched = true
            }
        }

        return touched && writeLines(lines, to: path)
    }

    /// `[theme_launcher] nvim_theme`: the colorscheme and the status line's
    /// palette as a Lua module init.lua reads (and, to follow a new theme in
    /// open editors, watches), so init.lua itself is never rewritten.
    private static func writeNvimTheme(_ name: String, palette: ThemeDefinition, to path: URL) -> Bool {
        let quoted: (String) -> String = {
            "\"" + $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        var lines = [
            "-- Written by kshell when a theme goes on. Don't edit it: init.lua reads it,",
            "-- and the next theme replaces it.",
            "return {",
            "  colorscheme = \(quoted(name)),",
            "  palette = {",
        ]
        for (key, value) in [("fg", palette.foreground), ("dim", palette.dim), ("accent", palette.accent), ("mid", palette.mid)] {
            if let value, !value.isEmpty { lines.append("    \(key) = \(quoted(value)),") }
        }
        lines += ["  },", "}", ""]
        return writeLines(lines, to: path)
    }

    /// Replace the quoted value of `key = "…"`, preserving indentation/alignment.
    private static func replacingValue(of key: String, with value: String, in line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix(key) else { return nil }
        let remainder = trimmed.dropFirst(key.count)
        guard remainder.first == " " || remainder.first == "\t" || remainder.first == "=" else { return nil }

        guard let equals = line.firstIndex(of: "="),
              let open = line[line.index(after: equals)...].firstIndex(of: "\""),
              let close = line[line.index(after: open)...].firstIndex(of: "\"") else { return nil }

        return line.replacingCharacters(in: open...close, with: "\"\(value)\"")
    }

    // MARK: - kshell

    /// Replace the `[theme]` section with this theme's palette (and name).
    private static func setShellThemeSection(_ theme: ThemeDefinition, path: URL) -> Bool {
        guard var lines = readLines(path) else { return false }
        let isHeader: (String) -> Bool = {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("[")
        }
        guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "[theme]" }) else {
            return false
        }

        var end = lines.count
        for index in (start + 1)..<lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || isHeader(trimmed) {
                end = index
                break
            }
        }
        // Keep exactly one blank line before whatever follows the section.
        if end < lines.count, lines[end].trimmingCharacters(in: .whitespaces).isEmpty {
            end += 1
        }

        var block = ["[theme]", "name = \"\(theme.name)\""]
        block.append(contentsOf: theme.palette.map { "\($0.key) = \"\($0.value)\"" })
        // a variant's name isn't its flagship's, so it says which it wears
        if let effects = theme.effects, !effects.isEmpty { block.append("effects = \"\(effects)\"") }
        block.append("")

        lines.replaceSubrange(start..<end, with: block)
        return writeLines(lines, to: path)
    }

    // MARK: - wallpaper

    private static func setWallpaper(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        if ["mp4", "mov", "m4v"].contains(ext) {
            desktop.run("lwp set \(Shell.quote(url.path))")
            return
        }
        desktop.setPicture(url)
    }

    // MARK: - file helpers

    private static func readLines(_ url: URL) -> [String]? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return text.components(separatedBy: "\n")
    }

    private static func writeLines(_ lines: [String], to url: URL) -> Bool {
        do {
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }
}

/// Live theme list for the picker. A store (rather than rebuilding the whole
/// panel on every config reload) means applying a theme never re-creates the
/// window, so the picker can't blink or re-animate underneath the pointer.
final class ThemeStore: ObservableObject {
    @Published var themes: [ThemeDefinition] = []
    @Published var activeName: String?
    /// Each theme's wallpaper, downsampled, by theme name. Decoded off the
    /// main thread: the flagship wallpapers are 6 MB PNGs, and decoding ten
    /// of them as the panel opened stalled its animation.
    @Published var previews: [String: NSImage] = [:]
    var config = ThemeLauncherConfig()

    func apply(_ theme: ThemeDefinition, then completion: () -> Void) {
        // The cards keep the list they were drawn with (it's only republished
        // when the names change), so apply the theme as the config has it now:
        // an edited blur or colour would otherwise wait for a restart.
        let theme = config.themes.first { $0.name == theme.name } ?? theme
        _ = ThemeApplier.apply(theme, config: config)
        activeName = theme.name
        completion()
    }

    func loadPreviews() {
        let wanted = themes.compactMap { theme -> (String, URL)? in
            guard previews[theme.name] == nil, let path = theme.wallpaper, !path.isEmpty else { return nil }
            return (theme.name, KShellPaths.resolve(path))
        }
        guard !wanted.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            for (name, url) in wanted {
                guard let image = WallpaperCatalog.thumbnail(for: url, maxPixel: 1100) else { continue }
                DispatchQueue.main.async { self?.previews[name] = image }
            }
        }
    }
}

/// The theme picker: a centred menu with every theme as a card, two to a
/// row, beside a big preview of the armed one — its wallpaper drifting, its
/// palette, what it dresses. Applying a theme re-colours kitty, neovim,
/// kshell and the wallpaper, and the menu stays open so themes can be tried
/// one after another. A theme's colour variants (`variant_of`) share its card
/// and are picked from a row of chips under the preview.
public final class ThemeLauncher {
    private let store = ThemeStore()
    private let overlay: OverlayLauncher

    public init(viewModel: BarViewModel, margin: CGFloat = 0, onApplied: @escaping () -> Void) {
        let store = self.store
        overlay = OverlayLauncher(
            viewModel: viewModel,
            centered: true,
            size: MenuSize.large,
            content: { onClose in
                AnyView(ThemeLauncherView(
                    viewModel: viewModel,
                    store: store,
                    onApply: { theme in store.apply(theme, then: onApplied) },
                    onClose: onClose
                ))
            }
        )
    }

    func update(config: ThemeLauncherConfig, activeName: String?) {
        store.config = config
        // Chameleon's card shows the picture it last took its colours from,
        // and those colours.
        let themes = config.themes.map(Chameleon.dressedForPicker)
        let dressing: (ThemeDefinition) -> String = { "\($0.name)|\($0.wallpaper ?? "")|\($0.accent ?? "")" }
        // Only republish when something actually changed — an unrelated config
        // reload shouldn't re-run the cards' animations.
        if store.themes.map(dressing) != themes.map(dressing) {
            for (old, new) in zip(store.themes, themes) where old.name == new.name && old.wallpaper != new.wallpaper {
                store.previews[new.name] = nil
            }
            store.themes = themes
        }
        if store.activeName != activeName {
            store.activeName = activeName
        }
        store.loadPreviews()
    }

    public func toggle() { overlay.toggle() }
    public func show(animated: Bool = true) { overlay.show(animated: animated) }
    public func hide(animated: Bool = true) { overlay.hide(animated: animated) }
    public var visible: Bool { overlay.visible }
}

struct ThemeLauncherView: View {
    @ObservedObject var viewModel: BarViewModel
    @ObservedObject var store: ThemeStore
    let onApply: (ThemeDefinition) -> Void
    let onClose: () -> Void

    @State private var selectedIndex: Int
    @State private var hovered: String?
    /// Stepped into the armed card's variants, and the variant armed there.
    @State private var variantMenu = false
    @State private var variantIndex = 0
    @State private var hoveredVariant: String?
    @FocusState private var focused: Bool
    @Namespace private var highlight

    /// Cards sit two to a row.
    private let columns = 2

    init(
        viewModel: BarViewModel,
        store: ThemeStore,
        onApply: @escaping (ThemeDefinition) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.store = store
        self.onApply = onApply
        self.onClose = onClose
        // Start on the active theme: changing the selection in `onAppear` would
        // run the card/scroll animations while the panel is still opening.
        let active = store.activeName ?? viewModel.theme.name
        let families = Self.families(of: store.themes)
        _selectedIndex = State(initialValue: families.firstIndex { family in
            Self.members(of: family, in: store.themes).contains { $0.name == active }
        } ?? 0)
    }

    private var bar: BarConfig { viewModel.appearance }
    private var theme: Theme { viewModel.theme }
    private var accent: Color { theme.accent?.color ?? .accentColor }
    private var foreground: Color { theme.foreground?.color ?? .white }
    private var activeName: String? { store.activeName ?? theme.name }
    private var themes: [ThemeDefinition] { store.themes }
    private var palette: KitPalette { KitPalette(theme: theme, bar: bar) }
    /// One card per family: the themes that aren't a variant of another.
    private var families: [ThemeDefinition] { Self.families(of: themes) }
    private var family: ThemeDefinition? { families.indices.contains(selectedIndex) ? families[selectedIndex] : nil }
    /// The armed family's themes, the family first.
    private var variants: [ThemeDefinition] { family.map { Self.members(of: $0, in: themes) } ?? [] }
    /// What the preview shows: the variant armed in the menu, else the card's face.
    private var selected: ThemeDefinition? {
        if variantMenu, variants.indices.contains(variantIndex) { return variants[variantIndex] }
        return family.map(face)
    }

    /// The themes that get a card: those that aren't a variant, and variants
    /// whose family isn't configured.
    static func families(of themes: [ThemeDefinition]) -> [ThemeDefinition] {
        let names = Set(themes.map { $0.name.lowercased() })
        return themes.filter { theme in theme.variantOf.map { !names.contains($0.lowercased()) } ?? true }
    }

    static func members(of family: ThemeDefinition, in themes: [ThemeDefinition]) -> [ThemeDefinition] {
        [family] + themes.filter { $0.name != family.name && $0.variantOf?.lowercased() == family.name.lowercased() }
    }

    /// A family's card wears the variant being worn, if it's one of them.
    private func face(_ family: ThemeDefinition) -> ThemeDefinition {
        Self.members(of: family, in: themes).first { $0.name == activeName } ?? family
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if themes.isEmpty {
                empty
            } else {
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        grid
                            .frame(width: geo.size.width * 0.56)
                        preview
                            .frame(width: geo.size.width * 0.44)
                    }
                }
            }
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .modifier(PanelSurface(viewModel: viewModel, edge: .top, fallback: SheetShape(radius: 22)))
        .focusable()
        .focusEffectDisabled()   // the system focus ring is drawn as a rectangle,
                                 // which leaves red line stubs where the sheet's
                                 // rounded corners clip it
        .focused($focused)
        .modifier(VimListKeys(move: vimMove, jump: jump))
        .onKeyPress(.upArrow) { vimMove(-columns) }
        .onKeyPress(.downArrow) { vimMove(columns) }
        .onKeyPress(.leftArrow) { vimMove(-1) }
        .onKeyPress(.rightArrow) { vimMove(1) }
        .onKeyPressOnce(.return) { applySelection(); return .handled }
        .onKeyPress(.escape) { back(); return .handled }
        .onExitCommand { back() }
        .onAppear {
            store.loadPreviews()
            refocus()
        }
        .onPanelKey {
            refocus()
        }
    }

    private var header: some View {
        KitHeader(
            icon: "paintpalette.fill",
            title: "Themes",
            subtitle: [activeName.map { "Wearing \($0)" }, "\(families.count) themes"]
                .compactMap { $0 }.joined(separator: " · "),
            palette: palette
        )
    }

    // MARK: - the cards

    /// Cards share out the height, so a short list fills the pane rather than
    /// stopping halfway; a long one scrolls.
    private var grid: some View {
        GeometryReader { geo in
            let rows = max(1, (families.count + columns - 1) / columns)
            let fit = (geo.size.height - 24 - CGFloat(rows - 1) * 10) / CGFloat(rows)
            let height = min(max(fit, 82), 112)
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns),
                              spacing: 10) {
                        ForEach(Array(families.enumerated()), id: \.element.name) { index, item in
                            let members = Self.members(of: item, in: themes)
                            card(item, selected: index == selectedIndex,
                                 active: members.contains { $0.name == activeName }, height: height)
                                .id(item.name)
                                .onTapGesture {
                                    if selectedIndex == index {
                                        if members.count > 1 { toggleVariants() } else { applySelection() }
                                    } else {
                                        withAnimation(.kSelect) { selectedIndex = index }
                                    }
                                }
                                .cascade(index, from: .top)
                        }
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 8)
                    .padding(.vertical, 12)
                }
                .onChange(of: selectedIndex) { _, newValue in
                    withAnimation(.kSelect) { variantMenu = false }
                    guard families.indices.contains(newValue) else { return }
                    withAnimation(.kLayout) {
                        proxy.scrollTo(families[newValue].name, anchor: .center)
                    }
                }
            }
        }
    }

    private func card(_ family: ThemeDefinition, selected: Bool, active: Bool, height: CGFloat) -> some View {
        let item = face(family)
        let members = Self.members(of: family, in: themes)
        let open = selected || hovered == family.name
        let flagship = Flagship(item)
        // a flagship is dressed in its own colours, not the picker's
        let ownAccent = colour(item.accent) ?? accent
        let ownHighlight = colour(item.highlight) ?? accent
        let thumbHeight = height - 22
        return HStack(spacing: 12) {
            thumbnail(item)
                .frame(width: thumbHeight * 1.45, height: thumbHeight)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(ownAccent.opacity(open ? 0.9 : 0.22), lineWidth: open ? 1.4 : 1))
                .overlay(alignment: .topLeading) {
                    if active {
                        wornBadge(ownAccent)
                            .padding(5)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .shadow(color: ownAccent.opacity(open ? 0.5 : 0), radius: 9)
                .scaleEffect(open ? 1.03 : 1)

            VStack(alignment: .leading, spacing: 8) {
                if let flagship {
                    FlagshipName(flagship: flagship, name: family.name, family: bar.fontFamily,
                                 accent: ownAccent, highlight: ownHighlight,
                                 foreground: selected ? foreground : foreground.opacity(0.85), open: open)
                } else {
                    Text(family.name)
                        .font(.custom(bar.fontFamily, size: 14.5))
                        .foregroundColor(selected ? foreground : foreground.opacity(0.78))
                }
                paletteStrip(item, open: open)
                if members.count > 1 {
                    variantChip(members, worn: item.name, open: open)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(height: height)
        .flagshipFlair(flagship, accent: ownAccent, highlight: ownHighlight, open: open)
        .kitCard(selected: selected, hovered: hovered == family.name, palette: palette, highlight: highlight)
        .contentShape(Rectangle())
        .onHover { inside in hovered = inside ? family.name : (hovered == family.name ? nil : hovered) }
        .animation(.kBouncy, value: open)
        .animation(.kBouncy, value: active)
    }

    /// The worn theme's mark: a tick on its picture's corner.
    private func wornBadge(_ tint: Color) -> some View {
        Image(systemName: "checkmark")
            .font(.system(size: 8.5, weight: .heavy))
            .foregroundColor(.black.opacity(0.8))
            .frame(width: 17, height: 17)
            .background(Circle().fill(tint))
            .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 1))
            .shadow(color: tint.opacity(0.8), radius: 5)
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
    }

    /// The theme's colours as one bar, which comes apart into its pieces when
    /// the card is armed or under the pointer.
    private func paletteStrip(_ item: ThemeDefinition, open: Bool) -> some View {
        let colours = [item.background, item.accent, item.highlight, item.mid, item.dim, item.foreground]
        return HStack(spacing: open ? 2.5 : 0) {
            ForEach(Array(colours.enumerated()), id: \.offset) { _, hex in
                RoundedRectangle(cornerRadius: open ? 2.5 : 0, style: .continuous)
                    .fill(colour(hex) ?? Color.white.opacity(0.08))
                    .frame(width: 14, height: open ? 9 : 7)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: open ? 3 : 3.5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 3.5, style: .continuous)
            .stroke(Color.white.opacity(open ? 0 : 0.14), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
    }

    /// A family's variants: a dot in each one's accent, the worn one ringed,
    /// and how many there are.
    private func variantChip(_ members: [ThemeDefinition], worn: String, open: Bool) -> some View {
        HStack(spacing: 5) {
            HStack(spacing: open ? 3.5 : 2) {
                ForEach(members, id: \.name) { member in
                    let tint = colour(member.accent) ?? accent
                    Circle()
                        .fill(tint)
                        .frame(width: 5.5, height: 5.5)
                        .padding(1.5)
                        .overlay(Circle().stroke(tint.opacity(member.name == worn ? 0.9 : 0), lineWidth: 1))
                        .shadow(color: tint.opacity(open ? 0.8 : 0), radius: 3)
                }
            }
            Text("\(members.count) variants")
                .font(.custom(bar.fontFamily, size: 9.5))
                .foregroundColor(foreground.opacity(open ? 0.7 : 0.45))
        }
        .padding(.leading, 4)
        .padding(.trailing, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(foreground.opacity(0.06)))
    }

    /// The theme's wallpaper, or its colours washed together until it loads.
    @ViewBuilder
    private func thumbnail(_ item: ThemeDefinition) -> some View {
        if let image = store.previews[item.name] {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .transition(.opacity)
        } else {
            LinearGradient(colors: [colour(item.background) ?? .black, colour(item.accent) ?? accent,
                                    colour(item.highlight) ?? accent],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(0.6)
        }
    }

    // MARK: - the preview

    @ViewBuilder
    private var preview: some View {
        if let item = selected {
            let ownAccent = colour(item.accent) ?? accent
            let ownHighlight = colour(item.highlight) ?? accent
            let active = item.name == activeName
            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .bottomLeading) {
                    // a clear box takes the size it's offered, and the picture
                    // fills it — a filling image on its own grows its parent
                    Color.clear
                        .overlay {
                            KenBurns(seed: item.name) { thumbnail(item) }
                                .id(item.name)
                                .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.08)),
                                                        removal: .opacity))
                        }
                        .clipped()
                    LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                        .allowsHitTesting(false)
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 5) {
                            if let flagship = Flagship(item) {
                                FlagshipName(flagship: flagship, name: item.name, family: bar.fontFamily,
                                             accent: ownAccent, highlight: ownHighlight, foreground: .white, open: true)
                                    .scaleEffect(1.35, anchor: .bottomLeading)
                                    .padding(.bottom, 4)
                            } else {
                                Text(item.name).font(.custom(bar.fontFamily, size: 20)).foregroundColor(.white)
                            }
                            HStack(spacing: 5) {
                                Image(systemName: wallpaperKind(item).symbol)
                                    .font(.system(size: 9, weight: .semibold))
                                Text(wallpaperKind(item).label)
                                    .font(.custom(bar.fontFamily, size: 10.5))
                            }
                            .foregroundColor(.white.opacity(0.72))
                        }
                        .id("label-\(item.name)")
                        .transition(.blurSwap)
                        Spacer()
                        applyButton(item, active: active, tint: ownAccent)
                    }
                    .padding(16)
                }
                .frame(maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(LinearGradient(colors: [ownAccent.opacity(0.6), ownHighlight.opacity(0.25)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                .shadow(color: ownAccent.opacity(0.35), radius: 16)

                if variants.count > 1 {
                    section("Variants") { variantStrip }
                }

                section("Palette") {
                    swatches(item)
                        .id("swatches-\(item.name)")
                        .transition(.opacity)
                }

                section("Dresses") {
                    HStack(spacing: 6) {
                        ForEach(targets(item), id: \.name) { target in
                            HStack(spacing: 4) {
                                Image(systemName: target.symbol)
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundColor(ownAccent)
                                Text(target.name)
                                    .font(.custom(bar.fontFamily, size: 10))
                                    .foregroundColor(foreground.opacity(0.78))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(ownAccent.opacity(0.1)))
                            .overlay(Capsule().stroke(ownAccent.opacity(0.28), lineWidth: 0.8))
                        }
                    }
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 16)
            .padding(.vertical, 12)
            .animation(.kLayout, value: selectedIndex)
            .animation(.kLayout, value: item.name)
        }
    }

    /// A labelled part of the preview.
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased())
                .font(.system(size: 8.5, weight: .semibold))
                .tracking(1.4)
                .foregroundColor(foreground.opacity(0.4))
            content()
        }
    }

    /// The armed family's variants as chips: the one shown is lit, the worn
    /// one ticked. ⏎ on the card steps into them — ←→ arm one, the preview
    /// follows, and ⏎ wears it.
    private var variantStrip: some View {
        HStack(spacing: 6) {
            ForEach(Array(variants.enumerated()), id: \.element.name) { index, item in
                let armed = variantMenu && index == variantIndex
                let shown = item.name == selected?.name
                let tint = colour(item.accent) ?? accent
                let tint2 = colour(item.highlight) ?? tint
                HStack(spacing: 6) {
                    Circle()
                        .fill(LinearGradient(colors: [tint, tint2], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 0.8))
                    Text(item.variantLabel)
                        .font(.custom(bar.fontFamily, size: 11))
                        .foregroundColor(shown ? foreground : foreground.opacity(0.6))
                    if item.name == activeName {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(tint)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(tint.opacity(shown ? 0.18 : (hoveredVariant == item.name ? 0.1 : 0.05))))
                .overlay(Capsule().stroke(tint.opacity(armed ? 0.95 : (shown ? 0.45 : 0.15)), lineWidth: armed ? 1.3 : 0.8))
                .shadow(color: tint.opacity(armed ? 0.55 : 0), radius: 7)
                .contentShape(Capsule())
                .onHover { inside in
                    hoveredVariant = inside ? item.name : (hoveredVariant == item.name ? nil : hoveredVariant)
                }
                .onTapGesture {
                    if armed { applySelection() } else {
                        withAnimation(.kSelect) {
                            variantMenu = true
                            variantIndex = index
                        }
                    }
                }
            }
        }
        .animation(.kSelect, value: variantIndex)
        .animation(.kSelect, value: variantMenu)
    }

    /// The palette as named tiles with their values.
    private func swatches(_ item: ThemeDefinition) -> some View {
        let named: [(String, String?)] = [("accent", item.accent), ("highlight", item.highlight), ("mid", item.mid),
                                          ("text", item.foreground), ("dim", item.dim), ("glass", item.background)]
        return HStack(spacing: 6) {
            ForEach(Array(named.enumerated()), id: \.offset) { _, entry in
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(colour(entry.1) ?? .clear)
                        .frame(height: 26)
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.white.opacity(0.16), lineWidth: 1))
                        .shadow(color: (colour(entry.1) ?? .clear).opacity(0.45), radius: 5)
                    Text(entry.0)
                        .font(.custom(bar.fontFamily, size: 9.5))
                        .foregroundColor(foreground.opacity(0.7))
                    Text((entry.1 ?? "—").uppercased().prefix(7))
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundColor(foreground.opacity(0.4))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func applyButton(_ item: ThemeDefinition, active: Bool, tint: Color) -> some View {
        Button { onApply(item) } label: {
            HStack(spacing: 5) {
                Image(systemName: active ? "checkmark.circle.fill" : "paintbrush.pointed.fill")
                Text(active ? "Wearing it" : "Wear it")
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(.black.opacity(0.82))
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(Capsule().fill(tint))
            .shadow(color: tint.opacity(0.6), radius: 9)
        }
        .buttonStyle(.plain)
        .pressBounce()
    }

    /// What's behind the desktop with this theme on.
    private func wallpaperKind(_ item: ThemeDefinition) -> (label: String, symbol: String) {
        if item.fromWallpaper { return ("colours from your wallpaper", "eyedropper.halffull") }
        if let shader = item.shader, !shader.isEmpty { return ("live wallpaper · \(shader)", "sparkles") }
        if item.liveWallpaper?.isEmpty == false { return ("video wallpaper", "play.rectangle") }
        return ("still wallpaper", "photo")
    }

    /// Which tools this theme touches.
    private func targets(_ item: ThemeDefinition) -> [(name: String, symbol: String)] {
        var parts: [(name: String, symbol: String)] = []
        if item.kitty?.isEmpty == false { parts.append(("kitty", "terminal")) }
        if item.nvim?.isEmpty == false { parts.append(("nvim", "chevron.left.forwardslash.chevron.right")) }
        if item.claude?.isEmpty == false { parts.append(("claude", "sparkle")) }
        if !item.fromWallpaper, item.wallpaper?.isEmpty == false || item.shader?.isEmpty == false {
            parts.append(("wallpaper", "photo"))
        }
        parts += [("tmux", "rectangle.split.2x1"), ("kshell", "menubar.rectangle")]
        return parts
    }

    private func colour(_ hex: String?) -> Color? {
        hex.flatMap { RGBA(hex: $0) }?.color
    }

    private var footer: some View {
        let hints: [(String, String)] = variantMenu ? [("←→", "variant"), ("⏎", "wear"), ("esc", "back")]
            : variants.count > 1 ? [("↑↓←→", "browse"), ("⏎", "variants"), ("esc", "close")]
            : [("↑↓←→", "browse"), ("⏎", "wear"), ("esc", "close")]
        return KitFooter(hints: hints, palette: palette) {
            Text(families.isEmpty ? "" : "\(selectedIndex + 1) / \(families.count)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(foreground.opacity(0.45))
                .contentTransition(.numericText())
                .animation(.kSelect, value: selectedIndex)
        }
    }

    private var empty: some View {
        KitEmpty(
            icon: "paintpalette",
            title: "No themes configured",
            detail: "Add [[theme_launcher.themes]] entries to config.toml",
            palette: palette
        )
    }

    private func vimMove(_ delta: Int) -> KeyPress.Result {
        move(delta)
        return .handled
    }

    private func jump(_ edge: VimEdge) -> KeyPress.Result {
        if variantMenu {
            withAnimation(.kSelect) { variantIndex = edge == .first ? 0 : variants.count - 1 }
            return .handled
        }
        guard !families.isEmpty else { return .handled }
        withAnimation(.kSelect) { selectedIndex = edge == .first ? 0 : families.count - 1 }
        return .handled
    }

    private func move(_ delta: Int) {
        if variantMenu {
            // the chips are a row: any step is one along
            withAnimation(.kSelect) { variantIndex = max(0, min(variants.count - 1, variantIndex + delta.signum())) }
            return
        }
        guard !families.isEmpty else { return }
        withAnimation(.kSelect) { selectedIndex = max(0, min(families.count - 1, selectedIndex + delta)) }
    }

    /// ⏎: wear the armed variant; on a card with variants, step into them on
    /// the one being worn; otherwise wear the card's theme.
    private func applySelection() {
        if variantMenu {
            if variants.indices.contains(variantIndex) { onApply(variants[variantIndex]) }
        } else if variants.count > 1 {
            toggleVariants()
        } else if let family {
            onApply(family)
        }
    }

    private func toggleVariants() {
        guard let family else { return }
        if !variantMenu {
            variantIndex = variants.firstIndex { $0.name == face(family).name } ?? 0
        }
        withAnimation(.kBouncy) { variantMenu.toggle() }
    }

    /// Esc steps out of the variants first, then closes the picker.
    private func back() {
        if variantMenu {
            withAnimation(.kSelect) { variantMenu = false }
        } else {
            onClose()
        }
    }

    private func refocus() {
        DispatchQueue.main.async { focused = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
    }
}
