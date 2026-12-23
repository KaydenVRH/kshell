import AppKit
import SwiftUI

/// Pictures of kshell's menus, drawn without putting anything on screen:
/// `kshell --render-menu kit out.png --theme Eclipse`. For checking a theme
/// or a layout while the display is busy with something else.
///
/// The content, the panel's outline and the theme's chrome are the real ones;
/// the frosted glass, which only the window server can draw, is stood in for
/// by the theme's tint over a dark backdrop.
public enum MenuPicture {
    /// Not the Claude menu, whose session would start a second process on the
    /// conversation the running kshell has open, nor Bluetooth, whose first
    /// look can put a permission prompt on screen.
    public static let names = ["launcher", "empty", "power", "dashboard", "calendar",
                               "notifications", "media", "island", "kit"]

    /// `config` as it would be with the theme called `name` on (any theme the
    /// switcher lists).
    public static func wearing(_ name: String, _ config: ShellConfig) -> ShellConfig? {
        guard let theme = config.themeLauncher.themes.first(where: { $0.name.lowercased() == name.lowercased() }) else {
            return nil
        }
        func colour(_ hex: String?) -> RGBA? { hex.flatMap { RGBA(hex: $0) } }
        var config = config
        config.theme.name = theme.name
        config.theme.effects = theme.effects ?? theme.name.lowercased()
        config.theme.accent = colour(theme.accent) ?? config.theme.accent
        config.theme.highlight = colour(theme.highlight) ?? config.theme.highlight
        config.theme.foreground = colour(theme.foreground) ?? config.theme.foreground
        config.theme.dim = colour(theme.dim) ?? config.theme.dim
        config.theme.mid = colour(theme.mid) ?? config.theme.mid
        if let background = colour(theme.background) {
            config.theme.background = background
            config.bar.background = background
        }
        return config
    }

    /// Draw the menu called `name` to `url`, `after` seconds from when it
    /// opens (its rows have cascaded in by one).
    public static func render(_ name: String, to url: URL, config: ShellConfig, after: Double = 1.6,
                              backdrop: URL? = nil) -> Bool {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return false }
        let viewModel = BarViewModel(config: config)
        viewModel.panelSurface = nil
        var size = MenuSize.medium(screen)
        let view: AnyView
        switch name {
        case "launcher":
            view = AnyView(LauncherView(viewModel: viewModel, placeholder: "Search apps…", style: .list,
                                        items: AppCatalog.items().prefix(30).map {
                LauncherItem(id: $0.url.path, name: $0.name, iconPath: $0.url.path)
            }, onSelect: { _ in }, onClose: {}))
        case "empty":
            view = AnyView(LauncherView(viewModel: viewModel, placeholder: "Search…", style: .list, items: [],
                                        onSelect: { _ in }, onClose: {}))
        case "power":
            size = NSSize(width: 600, height: 410)
            view = AnyView(LauncherView(viewModel: viewModel, placeholder: "Power…", style: .grid,
                                        items: PowerMenu.Action.allCases.map {
                LauncherItem(id: $0.rawValue, name: $0.title, symbol: $0.symbol)
            }, onSelect: { _ in }, onClose: {}))
        case "dashboard":
            size = NSSize(width: 880, height: 610)
            view = AnyView(DashboardView(viewModel: viewModel, data: DashboardData(), media: .shared, onClose: {}))
        case "calendar":
            size = MenuSize.large(screen)
            view = AnyView(CalendarView(viewModel: viewModel, agenda: CalendarAgenda(), onClose: {}))
        case "notifications":
            view = AnyView(NotificationCentreView(viewModel: viewModel, store: .shared, isMirroring: { false },
                                                  onClose: {}))
        case "media":
            size = NSSize(width: MediaCenter.width, height: MediaCenter.contentHeight)
            view = AnyView(MediaCenterView(viewModel: viewModel, monitor: .shared, onClose: {}))
        case "island":
            size = MediaIsland.expandedSize
            let island = MediaIslandState()
            island.progress = 1
            view = AnyView(MediaIslandView(viewModel: viewModel, monitor: .shared, island: island,
                                           fullSize: size, pillSize: MediaIsland.pillSize, onClose: {}))
        case "kit":
            size = NSSize(width: 760, height: 560)
            view = AnyView(KitSampler(palette: KitPalette(theme: viewModel.theme, bar: viewModel.appearance)))
        default:
            return false
        }

        let room: CGFloat = 60
        let full = NSRect(x: 0, y: 0, width: size.width + room * 2, height: size.height + room * 2)
        let panel = NSRect(x: room, y: room, width: size.width, height: size.height)
        let style = viewModel.panelStyle(for: .top, surface: PanelSurfaceSettings(radius: 22, filletRadius: 0))

        let root = NSView(frame: full)
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(srgbRed: 0.05, green: 0.055, blue: 0.08, alpha: 1).cgColor
        if let backdrop, let image = NSImage(contentsOf: backdrop) {
            root.layer?.contents = image
            root.layer?.contentsGravity = .resizeAspectFill
        }
        let container = NSView(frame: panel)
        container.wantsLayer = true
        let mask = CAShapeLayer()
        mask.path = PanelGeometry.path(in: NSRect(origin: .zero, size: size), style: style)
        container.layer?.mask = mask
        container.layer?.backgroundColor = viewModel.appearance.background.nsColor.cgColor
        let host = NSHostingView(rootView: AnyView(view.clearOfFlare().environment(\.panelGlassProvided, true)))
        host.frame = NSRect(origin: .zero, size: size)
        container.addSubview(host)
        root.addSubview(container)
        // never ordered in: it's only there for the views to live in
        let window = NSWindow(contentRect: full, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = viewModel.appearance.background.vibrancyAppearance
        window.contentView = root
        if let chrome = ThemeChromes.make() {
            chrome.frame = NSRect(origin: .zero, size: size)
            container.addSubview(chrome)
            chrome.fit(size: size, style: style)
            chrome.powerOn()
        }
        let end = Date().addingTimeInterval(after)
        while Date() < end {
            root.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return write(root, to: url)
    }

    static func write(_ view: NSView, to url: URL) -> Bool {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }
}

/// Every piece of the kit a theme dresses, on one card.
private struct KitSampler: View {
    let palette: KitPalette
    @Namespace private var highlight

    var body: some View {
        VStack(spacing: 0) {
            KitHeader(icon: "sparkles", title: "The kit", subtitle: "every piece a theme dresses", palette: palette) {
                HStack(spacing: 10) {
                    KitSpinner(palette: palette)
                    StatusPill(text: "connected", lit: true, palette: palette)
                    StatusPill(text: "away", lit: false, palette: palette)
                    KitToggle(isOn: true, palette: palette) {}
                    KitToggle(isOn: false, palette: palette) {}
                }
            }
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 8) {
                    ForEach(0..<4) { index in
                        HStack(spacing: 12) {
                            IconBubble(symbol: ["headphones", "keyboard", "iphone", "gamecontroller.fill"][index],
                                       active: index < 2, palette: palette)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(["Armed", "Hovered", "At rest", "At rest"][index])
                                    .font(.custom(palette.font, size: 13)).foregroundColor(palette.foreground)
                                Text("a row's second line")
                                    .font(.custom(palette.font, size: 10.5)).foregroundColor(palette.dim)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .kitCard(selected: index == 0, hovered: index == 1, palette: palette, highlight: highlight)
                    }
                    Spacer(minLength: 0)
                }
                KitEmpty(icon: "tray", title: "Nothing here yet", detail: "What fills an empty menu.", palette: palette)
            }
            .padding(16)
            KitFooter(hints: [("↑↓", "move"), ("⏎", "open"), ("esc", "close")], palette: palette) { EmptyView() }
        }
    }
}
