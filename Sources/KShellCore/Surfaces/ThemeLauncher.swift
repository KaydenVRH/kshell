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

    public static func apply(_ theme: ThemeDefinition, config: ThemeLauncherConfig) -> Result {        var result = Result()

        if let kitty = theme.kitty, !kitty.isEmpty {
            if applyKitty(kitty, theme: theme, config: config, path: KShellPaths.resolve(config.kittyConfig)) {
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
            if setNvimTheme(nvim, palette: theme, path: KShellPaths.resolve(config.nvimInit)) {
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
/// and are picked from a small menu that opens off it.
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
        // Only republish when something actually changed — an unrelated config
        // reload shouldn't re-run the cards' animations.
        if store.themes.map(\.name) != config.themes.map(\.name) {
            store.themes = config.themes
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
    /// The armed card's variant menu, and the variant armed in it.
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
        .onKeyPress(.leftArrow) { variantMenu ? .handled : vimMove(-1) }
        .onKeyPress(.rightArrow) { variantMenu ? .handled : vimMove(1) }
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
            subtitle: activeName.map { "Wearing \($0)" } ?? "\(families.count) themes",
            palette: palette
        )
    }

    // MARK: - the cards

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns),
                          spacing: 10) {
                    ForEach(Array(families.enumerated()), id: \.element.name) { index, item in
                        let members = Self.members(of: item, in: themes)
                        card(item, selected: index == selectedIndex,
                             active: members.contains { $0.name == activeName })
                            .id(item.name)
                            .anchorPreference(key: ArmedCardKey.self, value: .bounds) {
                                index == selectedIndex ? $0 : nil
                            }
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
            .overlayPreferenceValue(ArmedCardKey.self) { anchor in
                GeometryReader { geo in
                    if variantMenu, let anchor, let family {
                        variantMenuView(family, card: geo[anchor], in: geo.size)
                    }
                }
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

    private func card(_ family: ThemeDefinition, selected: Bool, active: Bool) -> some View {
        let item = face(family)
        let members = Self.members(of: family, in: themes)
        let open = selected || hovered == family.name
        let flagship = Flagship(item)
        // a flagship is dressed in its own colours, not the picker's
        let ownAccent = colour(item.accent) ?? accent
        let ownHighlight = colour(item.highlight) ?? accent
        return HStack(spacing: 12) {
            thumbnail(item)
                .frame(width: 84, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(ownAccent.opacity(open ? 0.9 : 0.25), lineWidth: open ? 1.4 : 1))
                .shadow(color: ownAccent.opacity(open ? 0.5 : 0), radius: 8)
                .scaleEffect(open ? 1.04 : 1)

            VStack(alignment: .leading, spacing: 6) {
                if let flagship {
                    FlagshipName(flagship: flagship, name: family.name, family: bar.fontFamily,
                                 accent: ownAccent, highlight: ownHighlight,
                                 foreground: selected ? foreground : foreground.opacity(0.85), open: open)
                } else {
                    Text(family.name)
                        .font(.custom(bar.fontFamily, size: 14.5))
                        .foregroundColor(selected ? foreground : foreground.opacity(0.78))
                }
                HStack(spacing: 8) {
                    orbs(item, fanned: open)
                    if members.count > 1 {
                        variantPips(members, worn: item.name, open: open)
                    }
                }
                .frame(height: 16, alignment: .leading)
            }
            Spacer(minLength: 0)
            if active {
                StatusPill(text: "Active", lit: true, palette: palette)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(10)
        .frame(minHeight: 78)
        .flagshipFlair(flagship, accent: ownAccent, highlight: ownHighlight, open: open)
        .kitCard(selected: selected, hovered: hovered == family.name, palette: palette, highlight: highlight)
        .contentShape(Rectangle())
        .onHover { inside in hovered = inside ? family.name : (hovered == family.name ? nil : hovered) }
        .animation(.kBouncy, value: open)
        .animation(.kBouncy, value: active)
    }

    /// The theme's colours as overlapping discs that fan out when the card is
    /// armed or under the pointer — the background disc carries the others.
    private func orbs(_ item: ThemeDefinition, fanned: Bool) -> some View {
        let colours = [item.background, item.accent, item.highlight, item.mid, item.dim]
        return HStack(spacing: fanned ? 3 : -6) {
            ForEach(Array(colours.enumerated()), id: \.offset) { index, hex in
                Circle()
                    .fill(colour(hex) ?? Color.white.opacity(0.08))
                    .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1))
                    .frame(width: 14, height: 14)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .zIndex(Double(colours.count - index))
                    .offset(y: fanned ? (index % 2 == 0 ? -2 : 2) : 0)
            }
        }
    }

    /// A family's variants as a row of small accent dots, the worn one ringed:
    /// the card's hint that it opens a menu.
    private func variantPips(_ members: [ThemeDefinition], worn: String, open: Bool) -> some View {
        HStack(spacing: open ? 4 : 2.5) {
            ForEach(members, id: \.name) { member in
                let tint = colour(member.accent) ?? accent
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                    .padding(2)
                    .overlay(Circle().stroke(tint.opacity(member.name == worn ? 0.9 : 0), lineWidth: 1))
                    .shadow(color: tint.opacity(open ? 0.8 : 0), radius: 3)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .background(Capsule().fill(foreground.opacity(0.06)))
    }

    /// The armed card's variants, in a small menu hung under it (or over it,
    /// when the card sits too low): each with its colours, the worn one
    /// ticked. ↑↓ arm one — the preview follows — and ⏎ wears it.
    private func variantMenuView(_ family: ThemeDefinition, card: CGRect, in size: CGSize) -> some View {
        let list = Self.members(of: family, in: themes)
        let rowHeight: CGFloat = 34, spacing: CGFloat = 3, pad: CGFloat = 6
        let height = CGFloat(list.count) * rowHeight + CGFloat(list.count - 1) * spacing + pad * 2
        let width = max(min(card.width - 24, 260), 180)
        let below = card.maxY + 6 + height <= size.height
        let y = below ? card.maxY + 6 + height / 2 : card.minY - 6 - height / 2
        return VStack(spacing: spacing) {
            ForEach(Array(list.enumerated()), id: \.element.name) { index, item in
                let armed = index == variantIndex
                let tint = colour(item.accent) ?? accent
                HStack(spacing: 10) {
                    orbs(item, fanned: armed || hoveredVariant == item.name)
                        .frame(width: 80, alignment: .leading)
                    Text(item.variantLabel)
                        .font(.custom(bar.fontFamily, size: 12.5))
                        .foregroundColor(armed ? foreground : foreground.opacity(0.7))
                        .shadow(color: tint.opacity(armed ? 0.8 : 0), radius: 5)
                    Spacer(minLength: 0)
                    if item.name == activeName {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(tint)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: rowHeight)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(tint.opacity(armed ? 0.2 : (hoveredVariant == item.name ? 0.08 : 0))))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(tint.opacity(armed ? 0.75 : 0), lineWidth: 1))
                .shadow(color: tint.opacity(armed ? 0.45 : 0), radius: 7)
                .contentShape(Rectangle())
                .onHover { inside in
                    hoveredVariant = inside ? item.name : (hoveredVariant == item.name ? nil : hoveredVariant)
                }
                .onTapGesture {
                    if armed { applySelection() } else { withAnimation(.kSelect) { variantIndex = index } }
                }
            }
        }
        .padding(pad)
        .frame(width: width)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.ultraThickMaterial)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.45)))
        )
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke((selected.flatMap { colour($0.accent) } ?? accent).opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
        .animation(.kSelect, value: variantIndex)
        .position(x: card.midX, y: y)
        .transition(.scale(scale: 0.85, anchor: below ? .top : .bottom).combined(with: .opacity))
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
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                        .allowsHitTesting(false)
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 4) {
                            if let flagship = Flagship(item) {
                                FlagshipName(flagship: flagship, name: item.name, family: bar.fontFamily,
                                             accent: ownAccent, highlight: ownHighlight, foreground: .white, open: true)
                                    .scaleEffect(1.35, anchor: .bottomLeading)
                                    .padding(.bottom, 4)
                            } else {
                                Text(item.name).font(.custom(bar.fontFamily, size: 20)).foregroundColor(.white)
                            }
                            Text(item.shader.map { "live wallpaper · \($0)" } ?? "still wallpaper")
                                .font(.custom(bar.fontFamily, size: 10.5))
                                .foregroundColor(.white.opacity(0.7))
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
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ownAccent.opacity(0.4), lineWidth: 1))
                .shadow(color: ownAccent.opacity(0.35), radius: 16)

                swatches(item)
                    .id("swatches-\(item.name)")
                    .transition(.opacity)

                HStack(spacing: 6) {
                    Text("Dresses")
                        .font(.custom(bar.fontFamily, size: 10.5))
                        .foregroundColor(foreground.opacity(0.5))
                    ForEach(targets(item), id: \.self) { target in
                        Text(target)
                            .font(.custom(bar.fontFamily, size: 10))
                            .foregroundColor(foreground.opacity(0.75))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(ownAccent.opacity(0.14)))
                            .overlay(Capsule().stroke(ownAccent.opacity(0.35), lineWidth: 0.8))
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

    /// The palette as named discs with their values.
    private func swatches(_ item: ThemeDefinition) -> some View {
        let named: [(String, String?)] = [("accent", item.accent), ("highlight", item.highlight), ("mid", item.mid),
                                          ("text", item.foreground), ("dim", item.dim), ("glass", item.background)]
        return HStack(spacing: 0) {
            ForEach(Array(named.enumerated()), id: \.offset) { _, entry in
                VStack(spacing: 5) {
                    Circle()
                        .fill(colour(entry.1) ?? .clear)
                        .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                        .frame(width: 26, height: 26)
                        .shadow(color: (colour(entry.1) ?? .clear).opacity(0.6), radius: 5)
                    Text(entry.0)
                        .font(.custom(bar.fontFamily, size: 9.5))
                        .foregroundColor(foreground.opacity(0.65))
                    Text((entry.1 ?? "—").uppercased().prefix(7))
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundColor(foreground.opacity(0.4))
                }
                .frame(maxWidth: .infinity)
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

    /// Which tools this theme touches.
    private func targets(_ item: ThemeDefinition) -> [String] {
        var parts: [String] = []
        if item.kitty?.isEmpty == false { parts.append("kitty") }
        if item.nvim?.isEmpty == false { parts.append("nvim") }
        if item.claude?.isEmpty == false { parts.append("claude") }
        if item.wallpaper?.isEmpty == false || item.shader?.isEmpty == false { parts.append("wallpaper") }
        parts += ["tmux", "kshell"]
        return parts
    }

    private func colour(_ hex: String?) -> Color? {
        hex.flatMap { RGBA(hex: $0) }?.color
    }

    private var footer: some View {
        let hints: [(String, String)] = variantMenu ? [("↑↓", "variant"), ("⏎", "wear"), ("esc", "back")]
            : variants.count > 1 ? [("↑↓←→", "browse"), ("⏎", "variants")]
            : [("↑↓←→", "browse"), ("⏎", "wear")]
        return KitFooter(hints: hints, palette: palette) {
            Text("\(families.count) themes")
                .font(.custom(bar.fontFamily, size: 10.5))
                .foregroundColor(foreground.opacity(0.5))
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
            // the menu is a column: any step is one row
            withAnimation(.kSelect) { variantIndex = max(0, min(variants.count - 1, variantIndex + delta.signum())) }
            return
        }
        guard !families.isEmpty else { return }
        withAnimation(.kSelect) { selectedIndex = max(0, min(families.count - 1, selectedIndex + delta)) }
    }

    /// ⏎: wear the armed variant; on a card with variants, open its menu on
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

    /// Esc closes the variant menu first, then the picker.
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

/// Where the armed card sits, for the variant menu to hang off it.
private struct ArmedCardKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}
