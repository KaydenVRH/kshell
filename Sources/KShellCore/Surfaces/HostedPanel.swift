import AppKit
import SwiftUI

/// A kshell panel for another app: the theme's glass, outline, chrome and
/// open/close motion around a view the app supplies. kbrowse, the browser,
/// shows its pages in one, so it opens and closes the way kshell's own
/// panels do.
///
/// It reads kshell's config itself and follows it, but runs none of the bar's
/// widgets and plays none of a theme's boot sequences: it is only the panel.
/// A theme that changes while the panel is up applies the next time it opens.
public final class HostedPanel {
    private let content: NSView
    private let size: (NSScreen) -> NSSize
    private let loader = ConfigLoader()
    private var launcher: OverlayLauncher?
    private var stale = false

    /// Once the panel is up, and once it has gone.
    public var onShow: (() -> Void)?
    public var onHide: (() -> Void)?
    /// The config changed (a new theme, most often).
    public var onConfigChange: ((ShellConfig) -> Void)?

    public init(content: NSView, size: @escaping (NSScreen) -> NSSize) {
        self.content = content
        self.size = size
        loader.startWatching { [weak self] config in
            guard let self else { return }
            if self.visible { self.stale = true } else { self.launcher = nil }
            self.onConfigChange?(config)
        }
    }

    public var config: ShellConfig { loader.config }
    public var visible: Bool { launcher?.visible ?? false }

    public func show() { (launcher ?? makeLauncher()).show() }
    public func hide() { launcher?.hide() }
    public func toggle() { visible ? hide() : show() }

    private func makeLauncher() -> OverlayLauncher {
        var config = loader.config
        config.left = []
        config.center = []
        config.right = []
        // Sets the theme's effects (Arcane, Neon, …) the panel draws with.
        let viewModel = BarViewModel(config: config)
        // With the bar cut as the notch, the panel unfolds out of it like the
        // shell's own menus, the shell stretching its wings to meet it.
        viewModel.barHang = { [weak viewModel] screen in
            viewModel.flatMap { BarHang.remote(on: screen, appearance: $0.appearance) }
        }
        let content = content
        let launcher = OverlayLauncher(
            viewModel: viewModel,
            centered: true,
            size: size,
            // The glass and the theme's tint, as every panel's content puts
            // under itself (the panel window draws neither).
            content: { _ in
                AnyView(HostedContent(view: content)
                    .modifier(PanelSurface(viewModel: viewModel, edge: .top, fallback: SheetShape(radius: 22))))
            }
        )
        launcher.onShow = { [weak self] in self?.onShow?() }
        launcher.onHide = { [weak self] in
            guard let self else { return }
            if self.stale {
                self.stale = false
                self.launcher = nil
            }
            self.onHide?()
        }
        self.launcher = launcher
        return launcher
    }
}

/// The app's view, moved into each new panel: the panel is rebuilt every time
/// it opens, the view (and its pages) never is.
private struct HostedContent: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView {
        view.removeFromSuperview()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
