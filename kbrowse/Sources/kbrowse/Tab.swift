import AppKit
import WebKit

/// One page: its web view, what the tab strip shows of it, and what the
/// extension knows of it.
final class Tab: NSObject, WKWebExtensionTab, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    unowned let browser: BrowserWindow
    let webView: WKWebView
    /// A restored tab's page, loaded the first time the tab is shown.
    private var pendingURL: URL?
    private var pendingTitle: String?
    private var observations: [NSKeyValueObservation] = []
    private var downloads: [ObjectIdentifier: NSKeyValueObservation] = [:]

    init(browser: BrowserWindow, configuration: WKWebViewConfiguration) {
        self.browser = browser
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = true
        webView.translatesAutoresizingMaskIntoConstraints = false
        observations = [
            webView.observe(\.url) { [weak self] _, _ in self?.changed() },
            webView.observe(\.title) { [weak self] webView, _ in
                if !(webView.title ?? "").isEmpty { self?.pendingTitle = nil }
                self?.changed()
            },
            webView.observe(\.isLoading) { [weak self] _, _ in self?.changed() },
        ]
    }

    private func changed() { browser.tabChanged(self) }

    var url: URL? {
        if let url = webView.url, !BrowserWindow.isBlank(url) { return url }
        return pendingURL
    }

    var title: String {
        if let title = webView.title, !title.isEmpty, webView.url.map(BrowserWindow.isBlank) != true { return title }
        if let pendingTitle, !pendingTitle.isEmpty { return pendingTitle }
        return url.map(BrowserWindow.shown) ?? "New Tab"
    }

    var isBlank: Bool { url == nil }
    var isLoading: Bool { webView.isLoading }
    var isShowingFullscreenVideo: Bool { webView.fullscreenState != .notInFullscreen }

    func restore(url: URL, title: String?) {
        pendingURL = url
        pendingTitle = title
    }

    /// A restored tab loads when it's first shown, not all of them at launch.
    func wake() {
        guard let pendingURL else { return }
        self.pendingURL = nil
        webView.load(URLRequest(url: pendingURL))
    }

    /// The start page: nothing, in the theme's colour, while you type.
    func loadStartPage(_ theme: KShellTheme) {
        let c = theme.solidBackground.usingColorSpace(.sRGB) ?? .black
        let css = String(format: "rgb(%d,%d,%d)", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
        webView.loadHTMLString("<html><body style='background:\(css)'></body></html>", baseURL: nil)
    }

    /// ⌘-click or a middle click: the link in a tab behind this one.
    private static func wantsBackgroundTab(_ action: WKNavigationAction) -> Bool {
        action.modifierFlags.contains(.command) || action.buttonNumber == 2
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        if action.navigationType == .linkActivated, action.targetFrame != nil,
           Self.wantsBackgroundTab(action), let url = action.request.url {
            browser.newTab(url: url, after: self, select: false)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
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
        browser.say(error.localizedDescription, from: self)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let code = (error as NSError).code
        // Cancelled, or turned into a download: not failures.
        guard code != NSURLErrorCancelled, code != 102 else { return }
        browser.say(error.localizedDescription, from: self)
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
        browser.say("The page crashed; reloading", from: self)
        webView.reload()
    }

    // MARK: Downloads

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let destination = Tools.freeName(suggestedFilename, in: downloadsFolder)
        browser.say("Downloading \(destination.lastPathComponent)…", from: self)
        downloads[ObjectIdentifier(download)] = download.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let percent = Int(progress.fractionCompleted * 100)
            DispatchQueue.main.async {
                guard let self else { return }
                self.browser.say("Downloading \(destination.lastPathComponent): \(percent)%", from: self)
            }
        }
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        downloads[ObjectIdentifier(download)] = nil
        let name = download.progress.fileURL?.lastPathComponent ?? "file"
        browser.say("Downloaded \(name)", from: self)
        Tools.notify("Downloaded", name)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads[ObjectIdentifier(download)] = nil
        browser.say("Download failed: \(error.localizedDescription)", from: self)
    }

    // MARK: UI delegate

    /// target=_blank, window.open and sign-in pop-ups: a new tab, built from
    /// the configuration WebKit hands over (it must be that one, so the page
    /// keeps its `opener`). In an ordinary window a pop-up with a size gets a
    /// window of its own; the panel keeps everything, since a window would
    /// open behind it.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if !browser.isPanel, windowFeatures.width != nil || windowFeatures.height != nil {
            return browser.app.openWindow(url: nil, configuration: configuration).selected?.webView
        }
        return browser.newTab(configuration: configuration, after: self,
                              select: !Self.wantsBackgroundTab(action)).webView
    }

    func webViewDidClose(_ webView: WKWebView) {
        browser.close(self)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        browser.present(panel) { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        browser.present(alert) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        browser.present(alert) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.prompt)
    }

    // MARK: WKWebExtensionTab

    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { browser }
    func webView(for context: WKWebExtensionContext) -> WKWebView? { webView }
    func url(for context: WKWebExtensionContext) -> URL? { url }
    func title(for context: WKWebExtensionContext) -> String? { title }
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool { !webView.isLoading }
    func isSelected(for context: WKWebExtensionContext) -> Bool { browser.selected === self }

    func activate(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        browser.select(self)
        completionHandler(nil)
    }

    func loadURL(_ url: URL, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        webView.load(URLRequest(url: url))
        completionHandler(nil)
    }

    func reload(fromOrigin: Bool, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        if fromOrigin { webView.reloadFromOrigin() } else { webView.reload() }
        completionHandler(nil)
    }

    func close(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        browser.close(self)
        completionHandler(nil)
    }
}
