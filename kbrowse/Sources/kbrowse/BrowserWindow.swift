import AppKit
import WebKit

let downloadsFolder = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Downloads", isDirectory: true)

/// The panel: borderless, so it has to be told it may take the keyboard.
final class PanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// One page in a window. The panel is one of these; so are pop-ups (sign-in
/// windows) and ⌘N windows, which are ordinary windows AeroSpace tiles.
final class BrowserWindow: NSObject, NSWindowDelegate, NSTextFieldDelegate,
                           WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKWebExtensionWindow {
    unowned let app: App
    let isPanel: Bool
    let window: NSWindow
    let webView: WKWebView
    let addressBar = NSTextField()
    let blockerButton = NSButton(title: "uBO", target: nil, action: nil)
    let status = NSTextField(labelWithString: "")
    private let glass = NSVisualEffectView()
    private let tint = NSView()
    private let addressBox = NSView()
    lazy var tab = BrowserTab(owner: self)
    private var observations: [NSKeyValueObservation] = []
    private var downloads: [ObjectIdentifier: NSKeyValueObservation] = [:]

    init(app: App, configuration: WKWebViewConfiguration, panel: Bool) {
        self.app = app
        isPanel = panel
        webView = WKWebView(frame: .zero, configuration: configuration)
        if panel {
            let window = PanelWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
                                     styleMask: [.borderless, .fullSizeContentView], backing: .buffered, defer: false)
            window.hidesOnDeactivate = false
            window.becomesKeyOnlyIfNeeded = false
            window.level = .floating
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            self.window = window
        } else {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.setFrameAutosaveName("kbrowse")
            window.tabbingMode = .disallowed
        }
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = true

        addressBar.placeholderString = "Search or enter address"
        addressBar.delegate = self
        addressBar.isBordered = false
        addressBar.drawsBackground = false
        addressBar.focusRingType = .none
        addressBar.cell?.isScrollable = true
        addressBar.cell?.wraps = false
        addressBox.wantsLayer = true
        addressBox.layer?.cornerRadius = 7
        blockerButton.target = self
        blockerButton.action = #selector(showBlockerPopup)
        blockerButton.isBordered = false
        status.lineBreakMode = .byTruncatingMiddle

        // Glass under a wash of the theme's background, as kshell's panels are.
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.wantsLayer = true
        tint.wantsLayer = true
        if panel {
            glass.layer?.cornerRadius = 12
            glass.layer?.cornerCurve = .continuous
            glass.layer?.masksToBounds = true
            glass.layer?.borderWidth = 1
        }

        addressBar.translatesAutoresizingMaskIntoConstraints = false
        addressBox.addSubview(addressBar)
        let toolbar = NSStackView(views: [addressBox, blockerButton])
        toolbar.orientation = .horizontal
        toolbar.spacing = 10
        for view in [tint, toolbar, webView, status] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            glass.addSubview(view)
        }
        // Ordinary windows leave room for the traffic lights.
        let leading: CGFloat = panel ? 10 : 80
        NSLayoutConstraint.activate([
            tint.topAnchor.constraint(equalTo: glass.topAnchor),
            tint.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
            tint.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
            tint.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            addressBar.leadingAnchor.constraint(equalTo: addressBox.leadingAnchor, constant: 10),
            addressBar.trailingAnchor.constraint(equalTo: addressBox.trailingAnchor, constant: -10),
            addressBar.centerYAnchor.constraint(equalTo: addressBox.centerYAnchor),
            toolbar.topAnchor.constraint(equalTo: glass.topAnchor, constant: 7),
            toolbar.leadingAnchor.constraint(equalTo: glass.leadingAnchor, constant: leading),
            toolbar.trailingAnchor.constraint(equalTo: glass.trailingAnchor, constant: -10),
            toolbar.heightAnchor.constraint(equalToConstant: 28),
            addressBox.heightAnchor.constraint(equalTo: toolbar.heightAnchor),
            webView.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 7),
            webView.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            status.topAnchor.constraint(equalTo: webView.bottomAnchor, constant: 3),
            status.leadingAnchor.constraint(equalTo: glass.leadingAnchor, constant: 12),
            status.trailingAnchor.constraint(equalTo: glass.trailingAnchor, constant: -12),
            status.bottomAnchor.constraint(equalTo: glass.bottomAnchor, constant: -4),
        ])

        window.contentView = glass
        window.delegate = self
        window.isReleasedWhenClosed = false
        apply(app.theme)

        observations = [
            webView.observe(\.url) { [weak self] webView, _ in
                guard let self, self.window.firstResponder != self.addressBar.currentEditor() else { return }
                self.addressBar.stringValue = webView.url.map(Self.shown) ?? ""
            },
            webView.observe(\.title) { [weak self] webView, _ in
                self?.window.title = webView.title ?? "kbrowse"
            },
        ]
    }

    /// The start page: nothing, in the theme's colour, while you type.
    func loadStartPage() {
        let c = app.theme.solidBackground.usingColorSpace(.sRGB) ?? .black
        let css = String(format: "rgb(%d,%d,%d)", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
        webView.loadHTMLString("<html><body style='background:\(css)'></body></html>", baseURL: nil)
    }

    /// No `https://`, and nothing at all for the start page.
    static func shown(_ url: URL) -> String {
        if url.absoluteString == "about:blank" { return "" }
        if url.scheme == "https" { return String(url.absoluteString.dropFirst(8)) }
        return url.absoluteString
    }

    func apply(_ theme: KShellTheme) {
        window.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        tint.layer?.backgroundColor = theme.background.cgColor
        glass.layer?.borderColor = theme.accent.withAlphaComponent(0.45).cgColor
        webView.underPageBackgroundColor = theme.solidBackground
        addressBox.layer?.backgroundColor = theme.foreground.withAlphaComponent(0.08).cgColor
        addressBar.font = theme.font(14)
        addressBar.textColor = theme.foreground
        addressBar.placeholderAttributedString = NSAttributedString(
            string: "Search or enter address",
            attributes: [.foregroundColor: theme.dim, .font: theme.font(14)])
        blockerButton.attributedTitle = NSAttributedString(
            string: "uBO", attributes: [.foregroundColor: theme.accent, .font: theme.font(13)])
        status.font = theme.font(11)
        status.textColor = theme.dim
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(webView)
    }

    func say(_ text: String) {
        status.stringValue = text
    }

    // MARK: Panel

    /// Centred under kshell's bar, the size of a big kshell panel, dropping in.
    func present() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let screen else { return }
        let barAllowance: CGFloat = 44
        let size = NSSize(width: (screen.frame.width * 0.9).rounded(),
                          height: ((screen.frame.height - barAllowance) * 0.92).rounded())
        let origin = NSPoint(x: screen.frame.midX - size.width / 2,
                             y: screen.frame.maxY - barAllowance - size.height)
        let target = NSRect(origin: origin, size: size)
        window.setFrame(target.offsetBy(dx: 0, dy: 14), display: false)
        window.alphaValue = 0
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(target, display: true)
            window.animator().alphaValue = 1
        }
    }

    func dismiss(then done: @escaping () -> Void) {
        let frame = window.frame
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            window.animator().setFrame(frame.offsetBy(dx: 0, dy: 14), display: true)
            window.animator().alphaValue = 0
        }, completionHandler: { [window] in
            window.orderOut(nil)
            window.setFrame(frame, display: false)
            window.alphaValue = 1
            done()
        })
    }

    var isShowingFullscreenVideo: Bool { webView.fullscreenState != .notInFullscreen }

    // MARK: Address bar

    @objc func focusAddressBar(_ sender: Any?) {
        window.makeFirstResponder(addressBar)
        addressBar.currentEditor()?.selectAll(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline) {
            if let url = Self.destination(addressBar.stringValue) {
                webView.load(URLRequest(url: url))
                window.makeFirstResponder(webView)
            }
            return true
        }
        if selector == #selector(NSResponder.cancelOperation) {
            addressBar.stringValue = webView.url.map(Self.shown) ?? ""
            window.makeFirstResponder(webView)
            return true
        }
        return false
    }

    /// An address when it looks like one, a search otherwise.
    static func destination(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.contains("://"), let url = URL(string: text) { return url }
        if !text.contains(" "), text.contains(".") || text.hasPrefix("localhost"),
           let url = URL(string: (text.hasPrefix("localhost") ? "http://" : "https://") + text) {
            return url
        }
        var search = URLComponents(string: "https://duckduckgo.com/")!
        search.queryItems = [URLQueryItem(name: "q", value: text)]
        return search.url
    }

    // MARK: Actions

    @objc func reload(_ sender: Any?) { webView.reload() }
    @objc func goBack(_ sender: Any?) { webView.goBack() }
    @objc func goForward(_ sender: Any?) { webView.goForward() }
    @objc func zoomIn(_ sender: Any?) { webView.pageZoom += 0.1 }
    @objc func zoomOut(_ sender: Any?) { webView.pageZoom = max(0.3, webView.pageZoom - 0.1) }
    @objc func zoomReset(_ sender: Any?) { webView.pageZoom = 1 }

    @objc func find(_ sender: Any?) {
        // WKWebView answers the standard find bar on macOS.
        let item = NSMenuItem()
        item.tag = NSTextFinder.Action.showFindInterface.rawValue
        webView.performTextFinderAction(item)
    }

    @objc func showBlockerPopup(_ sender: Any?) {
        guard let context = app.context else {
            say("uBO Lite isn't loaded")
            return
        }
        context.performAction(for: tab)
    }

    /// The page's video in mpv instead: no ads, hardware decoding, and the tab
    /// stops playing.
    @objc func watchInMpv(_ sender: Any?) {
        guard let url = webView.url else { return }
        webView.evaluateJavaScript("document.querySelectorAll('video').forEach(v => v.pause())")
        let time = "Math.floor(document.querySelector('video')?.currentTime ?? 0)"
        webView.evaluateJavaScript(time) { [weak self] result, _ in
            var arguments = [
                "--force-window=immediate",
                "--ytdl-raw-options=extractor-args=youtube:player_client=default",
            ]
            if let seconds = result as? Int, seconds > 5 { arguments.append("--start=\(seconds)") }
            arguments.append(url.absoluteString)
            self?.say("mpv: \(url.absoluteString)")
            Tools.run("mpv", arguments)
        }
        if isPanel { app.hidePanel() }
    }

    @objc func downloadVideo(_ sender: Any?) { ytDlp(audio: false) }
    @objc func downloadAudio(_ sender: Any?) { ytDlp(audio: true) }

    func ytDlp(audio: Bool) {
        guard let url = webView.url else { return }
        var arguments = [
            "--newline", "--no-playlist",
            "--extractor-args", "youtube:player_client=default",
            "-P", downloadsFolder.path,
        ]
        if audio { arguments += ["-x", "--audio-format", "m4a"] }
        arguments.append(url.absoluteString)
        say("yt-dlp: starting…")
        Tools.run("yt-dlp", arguments, onLine: { [weak self] line in
            if line.hasPrefix("[download]") { self?.say("yt-dlp: " + line.dropFirst(11)) }
        }, onExit: { [weak self] code in
            let title = self?.webView.title ?? url.absoluteString
            self?.say(code == 0 ? "yt-dlp: done, \(title)" : "yt-dlp failed (\(code))")
            Tools.notify(code == 0 ? "Downloaded" : "Download failed", title)
        })
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.shouldPerformDownload ? .download : .allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let disposition = (response.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        let download = !response.canShowMIMEType || (response.isForMainFrame && disposition.hasPrefix("attachment"))
        decisionHandler(download ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        say(error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let code = (error as NSError).code
        // Cancelled, or turned into a download: not failures.
        guard code != NSURLErrorCancelled, code != 102 else { return }
        say(error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Debugging: KBROWSE_PROBE is an async function body run on each loaded
        // page, its result printed.
        if let probe = ProcessInfo.processInfo.environment["KBROWSE_PROBE"] {
            webView.callAsyncJavaScript(probe, arguments: [:], in: nil, in: .page) { result in
                print("probe \(webView.url?.absoluteString ?? ""): \(result)")
                fflush(stdout)
            }
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        say("The page crashed; reloading")
        webView.reload()
    }

    // MARK: Downloads

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let destination = Tools.freeName(suggestedFilename, in: downloadsFolder)
        say("Downloading \(destination.lastPathComponent)…")
        downloads[ObjectIdentifier(download)] = download.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let percent = Int(progress.fractionCompleted * 100)
            DispatchQueue.main.async { self?.say("Downloading \(destination.lastPathComponent): \(percent)%") }
        }
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        downloads[ObjectIdentifier(download)] = nil
        let name = download.progress.fileURL?.lastPathComponent ?? "file"
        say("Downloaded \(name)")
        Tools.notify("Downloaded", name)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads[ObjectIdentifier(download)] = nil
        say("Download failed: \(error.localizedDescription)")
    }

    // MARK: UI delegate

    /// A pop-up with a size (a sign-in window) gets a window of its own, with
    /// the configuration WebKit hands over (it must be that one). There are no
    /// tabs yet, so any other new-tab link opens here.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if windowFeatures.width != nil || windowFeatures.height != nil {
            return app.openWindow(url: nil, configuration: configuration).webView
        }
        webView.load(action.request)
        return nil
    }

    func webViewDidClose(_ webView: WKWebView) {
        window.performClose(nil)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.beginSheetModal(for: window) { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.prompt)
    }

    // MARK: Window

    /// ⌘W puts the panel away; it keeps its page for next time.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard isPanel else { return true }
        app.hidePanel()
        return false
    }

    func windowWillClose(_ notification: Notification) {
        app.closed(self)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        app.controller.didActivateTab(tab, previousActiveTab: nil)
        app.controller.didFocusWindow(self)
    }

    // MARK: WKWebExtensionWindow

    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] { [tab] }
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { tab }
    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType { .normal }
    func windowState(for context: WKWebExtensionContext) -> WKWebExtension.WindowState { .normal }
    func isPrivate(for context: WKWebExtensionContext) -> Bool { false }
    func frame(for context: WKWebExtensionContext) -> CGRect { window.frame }
}

/// The extension's view of a window's one page.
final class BrowserTab: NSObject, WKWebExtensionTab {
    unowned let owner: BrowserWindow

    init(owner: BrowserWindow) { self.owner = owner }

    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { owner }
    func webView(for context: WKWebExtensionContext) -> WKWebView? { owner.webView }
    func url(for context: WKWebExtensionContext) -> URL? { owner.webView.url }
    func title(for context: WKWebExtensionContext) -> String? { owner.webView.title }
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool { !owner.webView.isLoading }
    func isSelected(for context: WKWebExtensionContext) -> Bool { owner.window.isKeyWindow }

    func loadURL(_ url: URL, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        owner.webView.load(URLRequest(url: url))
        completionHandler(nil)
    }

    func reload(fromOrigin: Bool, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        if fromOrigin { owner.webView.reloadFromOrigin() } else { owner.webView.reload() }
        completionHandler(nil)
    }

    func close(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        owner.window.performClose(nil)
        completionHandler(nil)
    }
}
