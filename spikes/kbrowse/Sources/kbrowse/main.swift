import AppKit
import WebKit

// kbrowse spike: one WKWebView per window, uBO Lite loaded through WebKit's
// web extension support, YouTube handed to mpv, downloads to ~/Downloads.

let downloadsFolder = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Downloads", isDirectory: true)

/// Pretend to be Safari: Google and YouTube serve worse pages to a bare WebKit.
let safariUserAgentSuffix = "Version/26.4 Safari/605.1.15"

/// The extension's popup, dashboard and storage need a context that is the
/// same one every launch.
let extensionIdentifier = "dev.kayden.kbrowse.ubol"

// MARK: - App

final class App: NSObject, NSApplicationDelegate, WKWebExtensionControllerDelegate {
    let controller = WKWebExtensionController(configuration: .default())
    var context: WKWebExtensionContext?
    var windows: [BrowserWindow] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.delegate = self
        buildMenu()
        NSApp.activate()
        Task { @MainActor in
            await loadBlocker()
            let start = CommandLine.arguments.dropFirst().first.flatMap(URL.init(string:))
            openWindow(url: start ?? URL(string: "https://www.youtube.com")!)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// uBO Lite's Safari build, from the app's Resources, or KBROWSE_UBOL.
    @MainActor
    func loadBlocker() async {
        let path = ProcessInfo.processInfo.environment["KBROWSE_UBOL"]
            ?? Bundle.main.resourceURL?.appendingPathComponent("ubol").path
        guard let path, FileManager.default.fileExists(atPath: path + "/manifest.json") else {
            NSLog("kbrowse: no uBO Lite found; browsing without a blocker")
            return
        }
        do {
            let ext = try await WKWebExtension(resourceBaseURL: URL(fileURLWithPath: path, isDirectory: true))
            let context = WKWebExtensionContext(for: ext)
            context.uniqueIdentifier = extensionIdentifier
            context.isInspectable = true
            for permission in ext.requestedPermissions {
                context.setPermissionStatus(.grantedExplicitly, for: permission)
            }
            for pattern in ext.allRequestedMatchPatterns {
                context.setPermissionStatus(.grantedExplicitly, for: pattern)
            }
            try controller.load(context)
            self.context = context
            for error in ext.errors { NSLog("kbrowse: uBO Lite: \(error)") }
            NSLog("kbrowse: loaded \(ext.displayName ?? "extension") \(ext.version ?? "")")
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                for error in context.errors { NSLog("kbrowse: uBO Lite context: \(error)") }
                NSLog("kbrowse: permissions \(context.currentPermissions.map(\.rawValue).sorted()), all hosts: \(context.hasAccessToAllHosts)")
            }
        } catch {
            NSLog("kbrowse: loading uBO Lite failed: \(error)")
        }
    }

    func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.webExtensionController = controller
        configuration.applicationNameForUserAgent = safariUserAgentSuffix
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        return configuration
    }

    @discardableResult
    func openWindow(url: URL?, configuration: WKWebViewConfiguration? = nil) -> BrowserWindow {
        let window = BrowserWindow(app: self, configuration: configuration ?? makeConfiguration())
        windows.append(window)
        controller.didOpenWindow(window)
        controller.didOpenTab(window.tab)
        window.show()
        if let url { window.webView.load(URLRequest(url: url)) }
        return window
    }

    func closed(_ window: BrowserWindow) {
        controller.didCloseTab(window.tab, windowIsClosing: true)
        controller.didCloseWindow(window)
        windows.removeAll { $0 === window }
    }

    var current: BrowserWindow? {
        windows.first { $0.window.isKeyWindow } ?? windows.last
    }

    // MARK: Extension controller

    func webExtensionController(_ controller: WKWebExtensionController,
                                openWindowsFor extensionContext: WKWebExtensionContext) -> [any WKWebExtensionWindow] {
        windows
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                focusedWindowFor extensionContext: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        current
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                openNewTabUsing configuration: WKWebExtension.TabConfiguration,
                                for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping ((any WKWebExtensionTab)?, (any Error)?) -> Void) {
        let window = openWindow(url: configuration.url)
        completionHandler(window.tab, nil)
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                presentActionPopup action: WKWebExtension.Action,
                                for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping ((any Error)?) -> Void) {
        guard let window = current, let popover = action.popupPopover else {
            completionHandler(nil)
            return
        }
        popover.show(relativeTo: window.blockerButton.bounds, of: window.blockerButton, preferredEdge: .minY)
        completionHandler(nil)
    }

    // MARK: Menu actions

    @objc func newWindow(_ sender: Any?) {
        openWindow(url: nil).focusAddressBar(nil)
    }

    @objc func openBlockerDashboard(_ sender: Any?) {
        guard let url = context?.optionsPageURL else { return }
        openWindow(url: url)
    }

    func buildMenu() {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [NSMenuItem]) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            item.submenu = menu
            main.addItem(item)
        }
        func item(_ title: String, _ action: Selector, _ key: String,
                  _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }
        submenu("kbrowse", [
            item("uBO Lite Dashboard", #selector(openBlockerDashboard), ",", target: self),
            .separator(),
            item("Quit kbrowse", #selector(NSApplication.terminate), "q"),
        ])
        submenu("File", [
            item("New Window", #selector(newWindow), "n", target: self),
            item("Open Location", #selector(BrowserWindow.focusAddressBar), "l"),
            item("Close Window", #selector(NSWindow.performClose), "w"),
        ])
        submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut), "x"),
            item("Copy", #selector(NSText.copy), "c"),
            item("Paste", #selector(NSText.paste), "v"),
            item("Select All", #selector(NSText.selectAll), "a"),
            .separator(),
            item("Find…", #selector(BrowserWindow.find), "f"),
        ])
        submenu("View", [
            item("Reload", #selector(BrowserWindow.reload), "r"),
            item("Back", #selector(BrowserWindow.goBack), "["),
            item("Forward", #selector(BrowserWindow.goForward), "]"),
            .separator(),
            item("Zoom In", #selector(BrowserWindow.zoomIn), "="),
            item("Zoom Out", #selector(BrowserWindow.zoomOut), "-"),
            item("Actual Size", #selector(BrowserWindow.zoomReset), "0"),
            .separator(),
            item("Toggle Full Screen", #selector(NSWindow.toggleFullScreen), "f", [.command, .control]),
        ])
        submenu("Media", [
            item("Watch in mpv", #selector(BrowserWindow.watchInMpv), "m", [.command, .shift]),
            item("Download with yt-dlp (video)", #selector(BrowserWindow.downloadVideo), "d", [.command, .shift]),
            item("Download with yt-dlp (audio)", #selector(BrowserWindow.downloadAudio), "a", [.command, .shift]),
        ])
        NSApp.mainMenu = main
    }
}

// MARK: - Window

/// One window, one tab: tabs come after the spike.
final class BrowserWindow: NSObject, NSWindowDelegate, NSTextFieldDelegate,
                           WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKWebExtensionWindow {
    unowned let app: App
    let window: NSWindow
    let webView: WKWebView
    let addressBar = NSTextField()
    let blockerButton = NSButton(title: "uBO", target: nil, action: nil)
    let status = NSTextField(labelWithString: "")
    lazy var tab = BrowserTab(owner: self)
    private var observations: [NSKeyValueObservation] = []
    private var downloads: [ObjectIdentifier: NSKeyValueObservation] = [:]

    init(app: App, configuration: WKWebViewConfiguration) {
        self.app = app
        webView = WKWebView(frame: .zero, configuration: configuration)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = true

        addressBar.placeholderString = "Search or enter address"
        addressBar.delegate = self
        addressBar.bezelStyle = .roundedBezel
        addressBar.font = .systemFont(ofSize: 13)
        blockerButton.target = self
        blockerButton.action = #selector(showBlockerPopup)
        blockerButton.bezelStyle = .accessoryBarAction
        status.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingMiddle

        let toolbar = NSStackView(views: [addressBar, blockerButton])
        toolbar.orientation = .horizontal
        toolbar.spacing = 8
        let content = NSView()
        for view in [toolbar, webView, status] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            // Leave room for the traffic lights in the full-size title bar.
            toolbar.topAnchor.constraint(equalTo: content.topAnchor, constant: 6),
            toolbar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 80),
            toolbar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            toolbar.heightAnchor.constraint(equalToConstant: 26),
            webView.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 6),
            webView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            status.topAnchor.constraint(equalTo: webView.bottomAnchor, constant: 2),
            status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            status.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            status.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -3),
        ])

        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = content
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("kbrowse")
        window.tabbingMode = .disallowed

        observations = [
            webView.observe(\.url) { [weak self] webView, _ in
                guard let self, self.window.firstResponder != self.addressBar.currentEditor() else { return }
                self.addressBar.stringValue = webView.url?.absoluteString ?? ""
            },
            webView.observe(\.title) { [weak self] webView, _ in
                self?.window.title = webView.title ?? "kbrowse"
            },
        ]
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(webView)
    }

    func say(_ text: String) {
        status.stringValue = text
    }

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
            addressBar.stringValue = webView.url?.absoluteString ?? ""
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
           let url = URL(string: "https://" + text) {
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
        if status.stringValue.hasPrefix("Loading") { say("") }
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

    /// target=_blank and window.open: a new window, with the configuration
    /// WebKit hands over (it must be that one).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        app.openWindow(url: nil, configuration: configuration).webView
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

// MARK: - Tools

enum Tools {
    /// Homebrew's tools, which an app launched from Finder doesn't have on PATH.
    static let environment: [String: String] = {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
        return environment
    }()

    static func run(_ tool: String, _ arguments: [String],
                    onLine: ((String) -> Void)? = nil, onExit: ((Int32) -> Void)? = nil) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [tool] + arguments
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        var buffer = Data()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            buffer.append(data)
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = String(decoding: buffer[..<newline], as: UTF8.self)
                buffer.removeSubrange(...newline)
                if let onLine { DispatchQueue.main.async { onLine(line) } }
            }
        }
        process.terminationHandler = { process in
            pipe.fileHandleForReading.readabilityHandler = nil
            let code = process.terminationStatus
            DispatchQueue.main.async { onExit?(code) }
        }
        do {
            try process.run()
        } catch {
            NSLog("kbrowse: \(tool): \(error)")
            onExit?(-1)
        }
    }

    static func notify(_ title: String, _ body: String) {
        func quoted(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        run("osascript", ["-e", "display notification \(quoted(body)) with title \(quoted(title))"])
    }

    /// `name`, or `name (2)` and so on when that's taken.
    static func freeName(_ name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = folder.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent(ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)")
            n += 1
        }
        return candidate
    }
}

// MARK: - Main

let application = NSApplication.shared
let delegate = App()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
