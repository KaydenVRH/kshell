import AppKit
import SwiftUI
import TOMLKit
import WebKit

/// Panels you make yourself: a web page in kshell's panel chrome. Each folder
/// in `~/.local/share/kshell/panels` is one, named after the folder:
///
///     globe/index.html   the page, loaded from its folder (so it can use its
///                        own scripts, styles and images)
///     globe/panel.toml   optional: `width`, `height`, and `feed`, a command
///                        whose output is handed to the page, a line at a time
///
/// `kshell trigger panel_toggle globe` (or `panel_open` / `panel_close`).
///
/// The page finds `window.kshell` ready when its scripts run:
/// `kshell.theme` (the theme's colours as CSS strings, and the bar's font),
/// `kshell.close()`, and `kshell.trigger(event, payload)`. Each line the feed
/// prints that is JSON arrives as a `kshell:feed` event on `window`, with the
/// parsed value as its `detail`. The feed runs only while the panel is open;
/// its stdin closes when the panel does. Esc closes the panel unless the page
/// calls `preventDefault()` on the key.
///
/// The folder lives outside the config directory on purpose: panels are
/// often private things, and the config is often a public dotfiles repo.
final class WebPanels {
    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share/kshell/panels", isDirectory: true)
    }

    private let viewModel: BarViewModel
    private var panels: [String: WebPanel] = [:]

    init(viewModel: BarViewModel) {
        self.viewModel = viewModel
    }

    func toggle(_ name: String) { panel(name)?.toggle() }
    func show(_ name: String) { panel(name)?.show() }
    func hide(_ name: String) { panels[name]?.hide() }
    func hideAll() { for panel in panels.values { panel.hide() } }

    /// Read from disk the first time it's asked for, so a new folder works
    /// without a reload; a changed `panel.toml` is read when the panel opens.
    private func panel(_ name: String) -> WebPanel? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/") else { return nil }
        if let panel = panels[name] { return panel }
        let folder = Self.directory.appendingPathComponent(name, isDirectory: true)
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("index.html").path) else {
            FileHandle.standardError.write(Data("kshell: panel \(name): no \(folder.path)/index.html\n".utf8))
            return nil
        }
        let panel = WebPanel(name: name, folder: folder, viewModel: viewModel)
        panels[name] = panel
        return panel
    }
}

/// What `panel.toml` says.
private struct WebPanelSpec {
    var width: Double = 1100
    var height: Double = 720
    var feed: String?

    init(folder: URL) {
        let file = folder.appendingPathComponent("panel.toml")
        guard let text = try? String(contentsOf: file, encoding: .utf8),
              let table = try? TOMLTable(string: text) else { return }
        if let v = table.number("width") { width = max(200, v) }
        if let v = table.number("height") { height = max(150, v) }
        if let v = table.string("feed"), !v.isEmpty { feed = v }
    }
}

final class WebPanel {
    private let name: String
    private let folder: URL
    private var spec: WebPanelSpec
    private let host = WebPanelHost()
    private var overlay: OverlayLauncher!
    private var feed: Process?
    private var feedInput: Pipe?

    init(name: String, folder: URL, viewModel: BarViewModel) {
        self.name = name
        self.folder = folder
        spec = WebPanelSpec(folder: folder)
        let host = host
        overlay = OverlayLauncher(
            viewModel: viewModel,
            centered: true,
            size: { [weak self] screen in
                let spec = self?.spec ?? WebPanelSpec(folder: folder)
                return NSSize(width: min(screen.frame.width * 0.9, spec.width),
                              height: min((screen.frame.height - MenuSize.barAllowance) * 0.9, spec.height))
            },
            content: { onClose in
                host.onClose = onClose
                return AnyView(WebPanelView(
                    page: folder.appendingPathComponent("index.html"),
                    folder: folder,
                    setup: WebPanel.setupScript(theme: viewModel.theme, font: viewModel.appearance.fontFamily),
                    host: host
                ))
            }
        )
        overlay.onShow = { [weak self] in self?.startFeed() }
        overlay.onHide = { [weak self] in
            self?.stopFeed()
            self?.host.detach()
        }
    }

    func toggle() { overlay.visible ? hide() : show() }

    func show() {
        spec = WebPanelSpec(folder: folder)
        overlay.show()
    }

    func hide() { overlay.hide() }

    private func startFeed() {
        guard feed == nil, let command = spec.feed else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "exec \(command)"]
        process.currentDirectoryURL = folder
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let host = host
        var pending = Data()
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            pending.append(chunk)
            var lines: [String] = []
            while let newline = pending.firstIndex(of: 0x0A) {
                let line = pending[pending.startIndex..<newline]
                pending.removeSubrange(pending.startIndex...newline)
                // Only JSON reaches the page, so a line can't be anything but data.
                if !line.isEmpty, (try? JSONSerialization.jsonObject(with: line, options: [.fragmentsAllowed])) != nil,
                   let text = String(data: line, encoding: .utf8) {
                    lines.append(text)
                }
            }
            if !lines.isEmpty {
                DispatchQueue.main.async { host.deliver(lines) }
            }
        }
        do {
            try process.run()
            feed = process
            feedInput = input
        } catch {
            FileHandle.standardError.write(Data("kshell: panel \(name): couldn't start its feed: \(error)\n".utf8))
        }
    }

    private func stopFeed() {
        try? feedInput?.fileHandleForWriting.close()
        feed?.terminate()
        feed = nil
        feedInput = nil
    }

    /// `window.kshell`, made before the page's own scripts run.
    private static func setupScript(theme: Theme, font: String) -> String {
        func css(_ c: RGBA?) -> Any {
            guard let c else { return NSNull() }
            return String(format: "rgba(%d,%d,%d,%.3f)", Int(c.r * 255), Int(c.g * 255), Int(c.b * 255), c.a)
        }
        let themeInfo: [String: Any] = [
            "name": theme.name ?? NSNull(),
            "accent": css(theme.accent),
            "highlight": css(theme.highlight),
            "foreground": css(theme.foreground),
            "dim": css(theme.dim ?? theme.foreground),
            "mid": css(theme.mid ?? theme.highlight),
            "background": css(theme.background),
            "font": font,
        ]
        let json = (try? JSONSerialization.data(withJSONObject: themeInfo))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return """
        (function () {
          var post = function (m) { window.webkit.messageHandlers.kshell.postMessage(m); };
          window.kshell = {
            theme: \(json),
            close: function () { post({ close: true }); },
            trigger: function (event, payload) { post({ event: String(event), payload: payload == null ? "" : String(payload) }); }
          };
          window.addEventListener("keydown", function (e) {
            if (e.key === "Escape") setTimeout(function () { if (!e.defaultPrevented) window.kshell.close(); }, 0);
          });
        })();
        """
    }
}

/// Between the panel, which outlives any one page, and the web view showing
/// it now: feed lines go to whichever page is up, held until it has loaded.
final class WebPanelHost: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    var onClose: (() -> Void)?
    private weak var webView: WKWebView?
    private var loaded = false
    private var queued: [String] = []

    func attach(_ view: WKWebView) {
        webView = view
        loaded = false
        queued.removeAll()
    }

    func detach() {
        webView = nil
        loaded = false
        queued.removeAll()
    }

    func deliver(_ lines: [String]) {
        guard loaded, let webView else {
            // Before the page is ready: keep the first and the latest few,
            // since a feed's first line often says how to read the rest.
            queued.append(contentsOf: lines)
            if queued.count > 40 { queued.removeSubrange(1..<(queued.count - 39)) }
            return
        }
        let calls = lines.map { "window.dispatchEvent(new CustomEvent('kshell:feed', { detail: \($0) }));" }
        webView.evaluateJavaScript(calls.joined(separator: "\n"))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        loaded = true
        show(webView)
        webView.window?.makeFirstResponder(webView)
        let waiting = queued
        queued.removeAll()
        if !waiting.isEmpty { deliver(waiting) }
    }

    /// A page that won't load is shown as it is, rather than an empty panel.
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { show(webView) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        show(webView)
    }

    /// The page was kept clear while it loaded, so it comes up whole instead
    /// of assembling itself in view.
    private func show(_ webView: WKWebView) {
        guard webView.alphaValue < 1 else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.reduced ? 0 : 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            webView.animator().alphaValue = 1
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if body["close"] as? Bool == true {
            onClose?()
        } else if let event = body["event"] as? String, !event.isEmpty {
            EventBus.post(event, payload: body["payload"] as? String ?? "")
        }
    }
}

private struct WebPanelView: NSViewRepresentable {
    let page: URL
    let folder: URL
    let setup: String
    let host: WebPanelHost

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let content = WKUserContentController()
        content.addUserScript(WKUserScript(source: setup, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.add(WeakMessageHandler(host), name: "kshell")
        config.userContentController = content
        let view = WKWebView(frame: .zero, configuration: config)
        // The page draws over the panel's own glass.
        view.setValue(false, forKey: "drawsBackground")
        view.underPageBackgroundColor = .clear
        view.navigationDelegate = host
        view.alphaValue = 0
        host.attach(view)
        view.loadFileURL(page, allowingReadAccessTo: folder)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    static func dismantleNSView(_ view: WKWebView, coordinator: ()) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "kshell")
    }
}

/// WebKit keeps its message handlers strongly; this keeps the host from being
/// held by the page that it outlives.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
