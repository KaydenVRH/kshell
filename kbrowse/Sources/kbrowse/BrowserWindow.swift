import AppKit
import KShellCore
import WebKit

let downloadsFolder = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Downloads", isDirectory: true)

/// A row of tabs, an address bar and the chosen tab's page. The panel is one
/// of these, inside kshell's panel (its glass, outline and motion); ⌘N makes
/// ordinary windows, which draw their own glass and which AeroSpace tiles.
final class BrowserWindow: NSObject, NSWindowDelegate, NSTextFieldDelegate, WKWebExtensionWindow {
    unowned let app: App
    let isPanel: Bool
    /// Everything this window shows. The panel hands it to kshell's panel,
    /// which is rebuilt each time it opens; this view, and its pages, stay.
    let root = NSView()
    private(set) var hosted: HostedPanel?
    private var ownWindow: NSWindow?

    private(set) var tabs: [Tab] = []
    private(set) var selected: Tab?
    /// Closed tabs, newest last, for ⌘⇧T.
    private var closedTabs: [(url: URL, title: String)] = []

    let strip = TabStrip()
    let addressBar = NSTextField()
    let blockerButton = NSButton(title: "uBO", target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private let addressBox = NSView()
    private let pageArea = NSView()
    private let glass = NSVisualEffectView()
    private let tint = NSView()

    /// The panel, the size of kshell's biggest, in the middle of what the bar leaves.
    static func panelSize(_ screen: NSScreen) -> NSSize {
        NSSize(width: (screen.frame.width * 0.9).rounded(),
               height: ((screen.frame.height - 44) * 0.9).rounded())
    }

    init(app: App, panel: Bool) {
        self.app = app
        isPanel = panel
        super.init()
        buildChrome()
        if panel {
            let hosted = HostedPanel(content: root, size: Self.panelSize)
            hosted.onConfigChange = { [weak app] _ in app?.themeChanged() }
            hosted.onShow = { [weak app] in app?.panelDidShow() }
            self.hosted = hosted
        } else {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.setFrameAutosaveName("kbrowse")
            window.tabbingMode = .disallowed
            window.isReleasedWhenClosed = false
            window.delegate = self
            // Glass under a wash of the theme's background, as kshell's panels are.
            glass.material = .hudWindow
            glass.blendingMode = .behindWindow
            glass.state = .active
            for view in [tint, root] {
                view.translatesAutoresizingMaskIntoConstraints = false
                glass.addSubview(view)
                NSLayoutConstraint.activate([
                    view.topAnchor.constraint(equalTo: glass.topAnchor),
                    view.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
                    view.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
                    view.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
                ])
            }
            tint.wantsLayer = true
            window.contentView = glass
            ownWindow = window
        }
        apply(app.theme)
    }

    var window: NSWindow? { root.window }

    private func buildChrome() {
        addressBar.placeholderString = "Search or enter address"
        addressBar.delegate = self
        addressBar.isBordered = false
        addressBar.drawsBackground = false
        addressBar.focusRingType = .none
        addressBar.cell?.isScrollable = true
        addressBar.cell?.wraps = false
        addressBox.wantsLayer = true
        addressBox.layer?.cornerRadius = 7
        addressBox.layer?.cornerCurve = .continuous
        blockerButton.target = self
        blockerButton.action = #selector(showBlockerPopup)
        blockerButton.isBordered = false
        blockerButton.toolTip = "uBO Lite (⌘, for its dashboard)"
        status.lineBreakMode = .byTruncatingMiddle
        pageArea.wantsLayer = true
        pageArea.layer?.cornerRadius = isPanel ? 8 : 0
        pageArea.layer?.cornerCurve = .continuous
        pageArea.layer?.masksToBounds = true

        strip.onSelect = { [weak self] i in self.map { $0.select($0.tabs[i]) } }
        strip.onClose = { [weak self] i in self.map { $0.close($0.tabs[i]) } }
        strip.onNew = { [weak self] in self?.newBlankTab() }

        addressBar.translatesAutoresizingMaskIntoConstraints = false
        addressBox.addSubview(addressBar)
        let addressRow = NSStackView(views: [addressBox, blockerButton])
        addressRow.orientation = .horizontal
        addressRow.spacing = 10
        for view in [strip, addressRow, pageArea, status] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        // The panel leaves room for its theme's chrome at the edges; an
        // ordinary window for its traffic lights.
        let inset: CGFloat = isPanel ? 16 : 10
        let top: CGFloat = isPanel ? 14 : 8
        NSLayoutConstraint.activate([
            strip.topAnchor.constraint(equalTo: root.topAnchor, constant: top),
            strip.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: isPanel ? inset : 80),
            strip.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            strip.heightAnchor.constraint(equalToConstant: 26),
            addressRow.topAnchor.constraint(equalTo: strip.bottomAnchor, constant: 6),
            addressRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            addressRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            addressRow.heightAnchor.constraint(equalToConstant: 28),
            addressBox.heightAnchor.constraint(equalTo: addressRow.heightAnchor),
            addressBar.leadingAnchor.constraint(equalTo: addressBox.leadingAnchor, constant: 10),
            addressBar.trailingAnchor.constraint(equalTo: addressBox.trailingAnchor, constant: -10),
            addressBar.centerYAnchor.constraint(equalTo: addressBox.centerYAnchor),
            pageArea.topAnchor.constraint(equalTo: addressRow.bottomAnchor, constant: 8),
            pageArea.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: isPanel ? inset : 0),
            pageArea.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: isPanel ? -inset : 0),
            status.topAnchor.constraint(equalTo: pageArea.bottomAnchor, constant: 3),
            status.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset + 2),
            status.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            status.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: isPanel ? -10 : -4),
        ])
    }

    func apply(_ theme: KShellTheme) {
        ownWindow?.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        root.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        tint.layer?.backgroundColor = theme.background.cgColor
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
        for tab in tabs { tab.webView.underPageBackgroundColor = theme.solidBackground }
        refreshStrip()
    }

    func say(_ text: String) {
        status.stringValue = text
    }

    /// Only the chosen tab speaks; the others' news would be confusing.
    func say(_ text: String, from tab: Tab) {
        if tab === selected { say(text) }
    }

    // MARK: Tabs

    @discardableResult
    func newTab(url: URL? = nil, configuration: WKWebViewConfiguration? = nil,
                after: Tab? = nil, select: Bool = true) -> Tab {
        let tab = Tab(browser: self, configuration: configuration ?? app.makeConfiguration())
        tab.webView.underPageBackgroundColor = app.theme.solidBackground
        let index = after.flatMap { tabs.firstIndex(of: $0) }.map { $0 + 1 } ?? tabs.count
        tabs.insert(tab, at: index)
        app.controller.didOpenTab(tab)
        if let url {
            tab.webView.load(URLRequest(url: url))
        } else if configuration == nil {
            tab.loadStartPage(app.theme)
        }
        if select || selected == nil { self.select(tab) }
        tabsChanged()
        return tab
    }

    /// A tab from a saved session: its page loads when it's first shown.
    func restoreTab(url: URL, title: String) {
        let tab = Tab(browser: self, configuration: app.makeConfiguration())
        tab.webView.underPageBackgroundColor = app.theme.solidBackground
        tab.restore(url: url, title: title)
        tabs.append(tab)
        app.controller.didOpenTab(tab)
    }

    @objc func newBlankTab(_ sender: Any? = nil) {
        newTab()
        focusAddressBar(nil)
    }

    func select(_ tab: Tab) {
        guard tabs.contains(tab) else { return }
        let previous = selected
        if previous !== tab {
            previous?.webView.removeFromSuperview()
            pageArea.addSubview(tab.webView)
            NSLayoutConstraint.activate([
                tab.webView.topAnchor.constraint(equalTo: pageArea.topAnchor),
                tab.webView.bottomAnchor.constraint(equalTo: pageArea.bottomAnchor),
                tab.webView.leadingAnchor.constraint(equalTo: pageArea.leadingAnchor),
                tab.webView.trailingAnchor.constraint(equalTo: pageArea.trailingAnchor),
            ])
            selected = tab
            tab.wake()
            app.controller.didActivateTab(tab, previousActiveTab: previous)
            say("")
        }
        showAddress()
        refreshStrip()
        window?.makeFirstResponder(tab.isBlank ? addressBar : tab.webView)
        app.sessionChanged()
    }

    func close(_ tab: Tab) {
        guard let index = tabs.firstIndex(of: tab) else { return }
        if let url = tab.url { closedTabs.append((url, tab.title)) }
        if closedTabs.count > 30 { closedTabs.removeFirst() }
        tab.webView.removeFromSuperview()
        tabs.remove(at: index)
        app.controller.didCloseTab(tab, windowIsClosing: false)
        if tab === selected { selected = nil }
        if tabs.isEmpty {
            if isPanel {
                // The last tab: the panel goes, and comes back with an empty one.
                newTab()
                app.hidePanel()
            } else {
                ownWindow?.performClose(nil)
            }
            return
        }
        if selected == nil { select(tabs[min(index, tabs.count - 1)]) }
        tabsChanged()
    }

    @objc func closeTab(_ sender: Any?) {
        if let selected { close(selected) }
    }

    @objc func reopenClosedTab(_ sender: Any?) {
        guard let last = closedTabs.popLast() else { return }
        newTab(url: last.url, after: selected)
    }

    @objc func selectNextTab(_ sender: Any?) { step(1) }
    @objc func selectPreviousTab(_ sender: Any?) { step(-1) }

    private func step(_ by: Int) {
        guard let selected, let index = tabs.firstIndex(of: selected), tabs.count > 1 else { return }
        select(tabs[(index + by + tabs.count) % tabs.count])
    }

    /// ⌘1–⌘8 the eighth tab at most; ⌘9 the last, as in every other browser.
    func selectTab(number: Int) {
        guard !tabs.isEmpty else { return }
        select(number == 9 ? tabs[tabs.count - 1] : tabs[min(number - 1, tabs.count - 1)])
    }

    func tabChanged(_ tab: Tab) {
        if tab === selected { showAddress() }
        refreshStrip()
        app.sessionChanged()
    }

    private func tabsChanged() {
        refreshStrip()
        app.sessionChanged()
    }

    private func refreshStrip() {
        let index = selected.flatMap { tabs.firstIndex(of: $0) } ?? 0
        strip.update(tabs.map { TabStrip.Item(title: $0.title, loading: $0.isLoading) },
                     selected: index, theme: app.theme)
        ownWindow?.title = selected?.title ?? "kbrowse"
    }

    /// Not while you're typing in it.
    private func showAddress() {
        guard addressBar.currentEditor() == nil else { return }
        addressBar.stringValue = selected?.url.map(Self.shown) ?? ""
    }

    // MARK: Showing

    func show() {
        ownWindow?.makeKeyAndOrderFront(nil)
        if let selected { ownWindow?.makeFirstResponder(selected.isBlank ? addressBar : selected.webView) }
    }

    /// After the panel opens: the keys go to the address bar on an empty tab,
    /// to the page otherwise.
    func focusForShow() {
        guard let selected, let window else { return }
        if selected.isBlank {
            focusAddressBar(nil)
        } else {
            window.makeFirstResponder(selected.webView)
            showAddress()
        }
    }

    /// A sheet on this window when there is one to hang it from, the app's own
    /// modal loop otherwise.
    func present(_ panel: NSSavePanel, then done: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window {
            panel.beginSheetModal(for: window, completionHandler: done)
        } else {
            done(panel.runModal())
        }
    }

    func present(_ alert: NSAlert, then done: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window {
            alert.beginSheetModal(for: window, completionHandler: done)
        } else {
            done(alert.runModal())
        }
    }

    // MARK: Address bar

    static func isBlank(_ url: URL) -> Bool {
        url.absoluteString == "about:blank" || url.scheme == nil
    }

    /// No `https://`, and nothing at all for an empty tab.
    static func shown(_ url: URL) -> String {
        if isBlank(url) { return "" }
        if url.scheme == "https" { return String(url.absoluteString.dropFirst(8)) }
        return url.absoluteString
    }

    @objc func focusAddressBar(_ sender: Any?) {
        window?.makeFirstResponder(addressBar)
        addressBar.currentEditor()?.selectAll(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline) {
            if let url = Self.destination(addressBar.stringValue) {
                if let selected {
                    selected.webView.load(URLRequest(url: url))
                    window?.makeFirstResponder(selected.webView)
                } else {
                    newTab(url: url)
                }
            }
            return true
        }
        if selector == #selector(NSResponder.cancelOperation) {
            addressBar.stringValue = selected?.url.map(Self.shown) ?? ""
            if let selected, !selected.isBlank { window?.makeFirstResponder(selected.webView) }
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

    private var page: WKWebView? { selected?.webView }

    @objc func reload(_ sender: Any?) { page?.reload() }
    @objc func goBack(_ sender: Any?) { page?.goBack() }
    @objc func goForward(_ sender: Any?) { page?.goForward() }
    @objc func zoomIn(_ sender: Any?) { page.map { $0.pageZoom += 0.1 } }
    @objc func zoomOut(_ sender: Any?) { page.map { $0.pageZoom = max(0.3, $0.pageZoom - 0.1) } }
    @objc func zoomReset(_ sender: Any?) { page?.pageZoom = 1 }

    @objc func find(_ sender: Any?) {
        // WKWebView answers the standard find bar on macOS.
        let item = NSMenuItem()
        item.tag = NSTextFinder.Action.showFindInterface.rawValue
        page?.performTextFinderAction(item)
    }

    @objc func showBlockerPopup(_ sender: Any?) {
        guard let context = app.context, let selected else {
            say("uBO Lite isn't loaded")
            return
        }
        context.performAction(for: selected)
    }

    /// The page's video in mpv instead: no ads, hardware decoding, and the tab
    /// stops playing.
    @objc func watchInMpv(_ sender: Any?) {
        guard let page, let url = page.url else { return }
        page.evaluateJavaScript("document.querySelectorAll('video').forEach(v => v.pause())")
        let time = "Math.floor(document.querySelector('video')?.currentTime ?? 0)"
        page.evaluateJavaScript(time) { [weak self] result, _ in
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
        guard let page, let url = page.url else { return }
        var arguments = [
            "--newline", "--no-playlist",
            "--extractor-args", "youtube:player_client=default",
            "-P", downloadsFolder.path,
        ]
        if audio { arguments += ["-x", "--audio-format", "m4a"] }
        arguments.append(url.absoluteString)
        say("yt-dlp: starting…")
        let title = page.title ?? url.absoluteString
        Tools.run("yt-dlp", arguments, onLine: { [weak self] line in
            if line.hasPrefix("[download]") { self?.say("yt-dlp: " + line.dropFirst(11)) }
        }, onExit: { [weak self] code in
            self?.say(code == 0 ? "yt-dlp: done, \(title)" : "yt-dlp failed (\(code))")
            Tools.notify(code == 0 ? "Downloaded" : "Download failed", title)
        })
    }

    var isShowingFullscreenVideo: Bool { selected?.isShowingFullscreenVideo ?? false }

    // MARK: Ordinary windows

    func windowWillClose(_ notification: Notification) {
        for tab in tabs { app.controller.didCloseTab(tab, windowIsClosing: true) }
        app.closed(self)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        app.controller.didFocusWindow(self)
    }

    // MARK: WKWebExtensionWindow

    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] { tabs }
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { selected }
    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType { .normal }
    func windowState(for context: WKWebExtensionContext) -> WKWebExtension.WindowState { .normal }
    func isPrivate(for context: WKWebExtensionContext) -> Bool { false }
    func frame(for context: WKWebExtensionContext) -> CGRect { window?.frame ?? .zero }
}
