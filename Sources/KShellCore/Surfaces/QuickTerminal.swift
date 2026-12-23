import AppKit
import SwiftTerm
import SwiftUI

/// The quick terminal (alt-enter): a real terminal in a kshell panel, for the
/// command you need right now without finding a window for it.
///
/// It is a whole terminal — SwiftTerm's xterm emulation over a PTY running
/// your login shell, so colours, the cursor, the mouse and full-screen
/// programs (vim, htop, fzf) all work — dressed in the theme: Chameleon's
/// sixteen colours, kitty's font, the panel's glass (in the notch's style,
/// unfolding black out of it). One shell lives as long as kshell does: hide the
/// panel mid-command and it's still there, running, when you bring it back.
/// `exit` ends it, closes the panel, and the next one starts fresh.
public final class QuickTerminal {
    private let viewModel: BarViewModel
    private let terminal: QuickTerminalView
    private let events = QuickTerminalEvents()
    private let state = QuickTerminalState()
    private var launcher: OverlayLauncher?
    private var running = false

    public init(viewModel: BarViewModel) {
        self.viewModel = viewModel
        terminal = QuickTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        events.owner = self
        terminal.processDelegate = events
        terminal.optionAsMetaKey = true
        dress()
    }

    public var visible: Bool { launcher?.visible ?? false }

    public func toggle() { visible ? hide() : show() }

    public func show() {
        if !running { start() }
        (launcher ?? makeLauncher()).show()
    }

    public func hide() { launcher?.hide() }

    /// The theme changed: new colours (and, next time it opens, a new panel).
    public func themeChanged() {
        dress()
        if !visible { launcher = nil }
    }

    private func makeLauncher() -> OverlayLauncher {
        let terminal = terminal
        let state = state
        let viewModel = viewModel
        let launcher = OverlayLauncher(
            viewModel: viewModel,
            centered: true,
            size: { screen in
                NSSize(width: min(screen.frame.width * 0.62, 980).rounded(),
                       height: min((screen.frame.height - MenuSize.barAllowance) * 0.6, 560).rounded())
            },
            content: { _ in
                AnyView(QuickTerminalPanel(terminal: terminal, state: state, viewModel: viewModel)
                    .modifier(PanelSurface(viewModel: viewModel, edge: .top, fallback: SheetShape(radius: 22))))
            }
        )
        launcher.onShow = { [weak self] in self?.focus() }
        self.launcher = launcher
        return launcher
    }

    /// Give the terminal the keys once its panel is up, and again a few turns
    /// later: the panel takes the keyboard over its first frames.
    private func focus(attempt: Int = 0) {
        if let window = terminal.window {
            window.makeFirstResponder(terminal)
        }
        guard attempt < 4 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.focus(attempt: attempt + 1) }
    }

    // MARK: the shell

    private func start() {
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        var environment = ProcessInfo.processInfo.environment
        // what a terminal tells the programs in it
        for line in Terminal.getEnvironmentVariables(termName: "xterm-256color") {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { environment[parts[0]] = parts[1] }
        }
        environment["COLORTERM"] = "truecolor"
        environment["TERM_PROGRAM"] = "kshell"
        if environment["LANG"] == nil { environment["LANG"] = "en_US.UTF-8" }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        state.title = "Terminal"
        terminal.getTerminal().resetToInitialState()
        // a login shell: launchd gives kshell a bare PATH, the profile builds yours
        terminal.startProcess(executable: shell, args: ["-l"],
                              environment: environment.map { "\($0.key)=\($0.value)" },
                              execName: "-" + (shell as NSString).lastPathComponent,
                              currentDirectory: home)
        running = true
    }

    fileprivate func ended() {
        running = false
        hide()
    }

    fileprivate func titled(_ title: String) {
        state.title = title.isEmpty ? "Terminal" : title
    }

    // MARK: its colours

    /// Chameleon's colours (the same sixteen kitty wears), kitty's font, and a
    /// clear ground: the panel's glass (or the notch's black) shows through.
    private func dress() {
        let theme = viewModel.theme
        let palette = Chameleon.saved()?.palette
        func colour(_ hex: String?) -> NSColor? {
            hex.flatMap(RGBA.init(hex:)).map { NSColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: 1) }
        }
        let foreground = colour(palette?.text) ?? theme.foreground.map { NSColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: 1) } ?? .white
        let accent = colour(palette?.accent) ?? theme.accent.map { NSColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: 1) } ?? .systemOrange
        if let ansi = palette?.ansi, ansi.count == 16 {
            terminal.installColors(ansi.compactMap { hex -> SwiftTerm.Color? in
                guard let c = RGBA(hex: hex) else { return nil }
                return SwiftTerm.Color(red: UInt16(c.r * 65535), green: UInt16(c.g * 65535), blue: UInt16(c.b * 65535))
            })
        }
        terminal.nativeForegroundColor = foreground
        terminal.nativeBackgroundColor = .clear
        terminal.caretColor = accent
        terminal.selectedTextBackgroundColor = accent.withAlphaComponent(0.35)
        terminal.font = Self.font(config: viewModel.appearance)
    }

    /// kitty's font when there is one (JetBrains Mono, say), the bar's
    /// otherwise, at a size for a panel.
    static func font(config: BarConfig) -> NSFont {
        let size: CGFloat = 14
        if let kitty = kittyFont(), let font = NSFontManager.shared.font(withFamily: kitty, traits: [], weight: 5, size: size) {
            return font
        }
        if let font = NSFontManager.shared.font(withFamily: config.fontFamily, traits: [], weight: 5, size: size) {
            return font
        }
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// `font_family` from kitty.conf.
    private static func kittyFont() -> String? {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/kitty/kitty.conf")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("font_family") else { continue }
            let family = trimmed.dropFirst("font_family".count).trimmingCharacters(in: .whitespaces)
            return family.isEmpty ? nil : family
        }
        return nil
    }
}

/// What the panel's header shows.
final class QuickTerminalState: ObservableObject {
    @Published var title = "Terminal"
}

/// The terminal itself: SwiftTerm's, with the edit keys a menu bar would
/// give it (kshell has none) and its shell's goings-on passed to kshell.
final class QuickTerminalView: LocalProcessTerminalView {

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.modifierFlags.contains(.command),
              window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "c": copy(self); return true
        case "v": paste(self); return true
        case "a": selectAll(self); return true
        case "k":
            // clear, as Terminal and kitty do: the screen and the scrollback
            send(txt: "\u{0C}")
            getTerminal().resetToInitialState()
            return true
        default: return super.performKeyEquivalent(with: event)
        }
    }

}

/// The shell's goings-on, passed to kshell: its title for the header, and
/// its end.
final class QuickTerminalEvents: LocalProcessTerminalViewDelegate {
    weak var owner: QuickTerminal?

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        DispatchQueue.main.async { [weak self] in self?.owner?.titled(title) }
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        DispatchQueue.main.async { [weak self] in self?.owner?.ended() }
    }
}

/// The panel round the terminal: a slim header, then the terminal filling the
/// rest.
struct QuickTerminalPanel: View {
    let terminal: QuickTerminalView
    @ObservedObject var state: QuickTerminalState
    @ObservedObject var viewModel: BarViewModel

    private var accent: SwiftUI.Color { viewModel.theme.accent?.color ?? .accentColor }
    private var dim: SwiftUI.Color { viewModel.theme.dim?.color ?? .gray }
    private var font: String { viewModel.appearance.fontFamily }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(accent)
                Text(state.title)
                    .contentTransition(.opacity)
                    .animation(.kHover, value: state.title)
                    .font(.custom(font, size: 12).weight(.semibold))
                    .foregroundColor(viewModel.theme.foreground?.color ?? .white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("alt-enter hides · exit ends")
                    .font(.custom(font, size: 10.5))
                    .foregroundColor(dim.opacity(0.8))
            }
            .padding(.horizontal, 18)
            .padding(.top, 13)
            .padding(.bottom, 9)
            TerminalHost(view: terminal)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
    }
}

/// The one terminal view, moved into each new panel: the panel is rebuilt
/// every time it opens, the terminal (and its shell) never is.
private struct TerminalHost: NSViewRepresentable {
    let view: QuickTerminalView

    func makeNSView(context: Context) -> NSView {
        view.removeFromSuperview()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
