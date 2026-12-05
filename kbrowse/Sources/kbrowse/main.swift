import AppKit
import WebKit

// kbrowse: a WebKit browser that lives in a kshell panel. uBO Lite through
// WebKit's web extension support, YouTube handed to mpv, downloads to
// ~/Downloads, kshell's theme and its panels' open/close motion.
//
// Driven by URLs, so it works whether or not it's running yet:
//   kbrowse://toggle  kbrowse://show  kbrowse://hide  kbrowse://open?url=…
// (kshell's `browser_toggle` / `browser_open` send these.) http(s) links
// from other apps open in the panel when kbrowse is the default browser.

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
    private(set) var panel: BrowserWindow!
    var theme = KShellTheme.load()
    /// A pinned panel stays up when you click away.
    private var pinned = false
    private var ready = false
    private var pending: [URL] = []
    private var sessionSave: DispatchWorkItem?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // URLs that arrive before launch finishes (the one that launched us).
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURLEvent(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.delegate = self
        buildMenu()
        watchKeys()
        watchClickAway()
        Task { @MainActor in
            await loadBlocker()
            panel = BrowserWindow(app: self, panel: true)
            windows.append(panel)
            controller.didOpenWindow(panel)
            restoreSession()
            ready = true
            let start = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") }.flatMap(URL.init(string:))
            if let start { pending.append(start) }
            if pending.isEmpty { showPanel() }
            let queued = pending
            pending.removeAll()
            queued.forEach(handle)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        sessionSave?.perform()
    }

    /// Clicking the Dock icon brings the panel back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    @objc func handleURLEvent(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: text) else { return }
        handle(url)
    }

    func handle(_ url: URL) {
        guard ready else {
            pending.append(url)
            return
        }
        guard url.scheme == "kbrowse" else {
            showPanel(loading: url)
            return
        }
        switch url.host {
        case "toggle": togglePanel()
        case "show": showPanel()
        case "hide": hidePanel()
        case "open":
            let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "url" }?.value
            showPanel(loading: target.flatMap(BrowserWindow.destination))
        default: NSLog("kbrowse: unknown command \(url)")
        }
    }

    // MARK: Panel

    private var panelVisible: Bool { panel?.hosted?.visible ?? false }

    func togglePanel() {
        panelVisible ? hidePanel() : showPanel()
    }

    /// The panel, opening `url` in a new tab (or the empty one that's chosen).
    func showPanel(loading url: URL? = nil) {
        guard let panel else { return }
        if let url {
            if let selected = panel.selected, selected.isBlank {
                selected.webView.load(URLRequest(url: url))
            } else {
                panel.newTab(url: url)
            }
        }
        // kshell's panel takes the keyboard without activating the app, the
        // way Spotlight does: macOS would refuse a background app activating
        // itself, and AeroSpace would chase an activated one to its workspace.
        if panelVisible {
            panel.window?.makeKeyAndOrderFront(nil)
            panel.focusForShow()
        } else {
            panel.hosted?.show()
        }
    }

    func panelDidShow() {
        // The panel's window takes the keyboard over the next few turns.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.panel.focusForShow() }
    }

    func hidePanel() {
        debug("hidePanel")
        panel?.hosted?.hide()
    }

    @objc func togglePin(_ sender: Any?) {
        pinned.toggle()
        panel?.say(pinned ? "Pinned: stays up when you click away (⌘⇧P to unpin)" : "Unpinned")
    }

    @objc func hidePanelAction(_ sender: Any?) { hidePanel() }

    /// Like a menu, the panel goes when you click elsewhere — unless it's
    /// pinned, or something of its own took the keys (uBO's popup, a sheet,
    /// a video gone full screen).
    private func watchClickAway() {
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil,
                                               queue: .main) { [weak self] note in
            guard let self, let panel = self.panel, note.object as? NSWindow === panel.window else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                debug("panel resigned key; key window now \(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "none")")
                guard self.panelVisible, !self.pinned, NSApp.keyWindow == nil,
                      !panel.isShowingFullscreenVideo else { return }
                self.hidePanel()
            }
        }
    }

    // MARK: Keys

    /// The shortcuts, here rather than in the menu: the menu's keys only work
    /// while the app is active, and the panel takes the keyboard without it.
    private func watchKeys() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.handleKey(event) else { return event }
            return nil
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
        let browser = current
        // ⌃Tab and ⌃⇧Tab, as in every browser.
        if event.keyCode == 48, modifiers == .control || modifiers == [.control, .shift] {
            modifiers.contains(.shift) ? browser?.selectPreviousTab(nil) : browser?.selectNextTab(nil)
            return browser != nil
        }
        guard modifiers.contains(.command), !modifiers.contains(.option), !modifiers.contains(.control) else { return false }
        let shift = modifiers.contains(.shift)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        func send(_ action: String) -> Bool { NSApp.sendAction(Selector(action), to: nil, from: nil) }

        switch (event.keyCode, shift) {
        case (33, false): browser?.goBack(nil); return true          // ⌘[
        case (30, false): browser?.goForward(nil); return true       // ⌘]
        case (33, true): browser?.selectPreviousTab(nil); return true // ⌘⇧[
        case (30, true): browser?.selectNextTab(nil); return true    // ⌘⇧]
        default: break
        }
        if !shift, let digit = Int(key), (1...9).contains(digit) {
            browser?.selectTab(number: digit)
            return true
        }
        switch (key, shift) {
        case ("t", false): browser?.newBlankTab(); return true
        case ("t", true): browser?.reopenClosedTab(nil); return true
        case ("w", false): browser?.closeTab(nil); return true
        case ("l", false): browser?.focusAddressBar(nil); return true
        case ("r", false): browser?.reload(nil); return true
        case ("f", false): browser?.find(nil); return true
        case ("=", false), ("+", _): browser?.zoomIn(nil); return true
        case ("-", false): browser?.zoomOut(nil); return true
        case ("0", false): browser?.zoomReset(nil); return true
        case ("p", true): togglePin(nil); return true
        case ("m", true): browser?.watchInMpv(nil); return true
        case ("d", true): browser?.downloadVideo(nil); return true
        case ("a", true): browser?.downloadAudio(nil); return true
        case (",", false): openBlockerDashboard(nil); return true
        case ("n", false): newWindow(nil); return true
        case ("h", false): hidePanel(); return true
        case ("q", false): NSApp.terminate(nil); return true
        case ("c", false): return send("copy:")
        case ("v", false): return send("paste:")
        case ("x", false): return send("cut:")
        case ("a", false): return send("selectAll:")
        case ("z", false): return send("undo:")
        case ("z", true): return send("redo:")
        default: return false
        }
    }

    // MARK: Theme

    func themeChanged() {
        theme = KShellTheme.load()
        windows.forEach { $0.apply(theme) }
    }

    // MARK: Session

    private static var sessionFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("kbrowse/session.json")
    }

    private struct Session: Codable {
        struct Tab: Codable {
            var url: String
            var title: String
        }
        var tabs: [Tab]
        var selected: Int
    }

    /// The panel's tabs, saved a moment after they change.
    func sessionChanged() {
        sessionSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveSession() }
        sessionSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func saveSession() {
        guard let panel else { return }
        let kept = panel.tabs.filter { $0.url != nil }
        let session = Session(
            tabs: kept.map { Session.Tab(url: $0.url!.absoluteString, title: $0.title) },
            selected: panel.selected.flatMap { kept.firstIndex(of: $0) } ?? 0)
        guard let data = try? JSONEncoder().encode(session) else { return }
        try? FileManager.default.createDirectory(at: Self.sessionFile.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: Self.sessionFile, options: .atomic)
    }

    private func restoreSession() {
        if let data = try? Data(contentsOf: Self.sessionFile),
           let session = try? JSONDecoder().decode(Session.self, from: data) {
            for tab in session.tabs {
                if let url = URL(string: tab.url) { panel.restoreTab(url: url, title: tab.title) }
            }
            if !panel.tabs.isEmpty {
                panel.select(panel.tabs[min(max(session.selected, 0), panel.tabs.count - 1)])
                return
            }
        }
        panel.newTab()
    }

    // MARK: Blocker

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
            NSLog("kbrowse: loaded \(ext.displayName ?? "extension") \(ext.version ?? "")")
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

    // MARK: Windows

    /// An ordinary window. Opened from the panel, the panel goes first: it
    /// floats above every window, so the new one would open behind it.
    @discardableResult
    func openWindow(url: URL?, configuration: WKWebViewConfiguration? = nil) -> BrowserWindow {
        let window = BrowserWindow(app: self, panel: false)
        windows.append(window)
        controller.didOpenWindow(window)
        window.newTab(url: url, configuration: configuration)
        hidePanel()
        NSApp.activate(ignoringOtherApps: true)
        window.show()
        return window
    }

    func closed(_ window: BrowserWindow) {
        controller.didCloseWindow(window)
        windows.removeAll { $0 === window }
    }

    /// The window with the keys, or the panel.
    var current: BrowserWindow? {
        windows.first { $0.window?.isKeyWindow == true } ?? panel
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
        let browser = (configuration.window as? BrowserWindow) ?? panel!
        let tab = browser.newTab(url: configuration.url, select: configuration.shouldBeActive)
        if browser.isPanel { showPanel() }
        completionHandler(tab, nil)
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

    // MARK: Menu

    @objc func newWindow(_ sender: Any?) {
        openWindow(url: nil).focusAddressBar(nil)
    }

    /// uBO Lite's dashboard, in a tab of the panel.
    @objc func openBlockerDashboard(_ sender: Any?) {
        guard let url = context?.optionsPageURL else { return }
        showPanel(loading: url)
    }

    @objc private func newTabAction(_ sender: Any?) { current?.newBlankTab() }

    /// The menu is for finding things; the keys it shows are handled in `handleKey`.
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
            item("Hide Panel", #selector(hidePanelAction), "h", target: self),
            item("Quit kbrowse", #selector(NSApplication.terminate), "q"),
        ])
        submenu("File", [
            item("New Tab", #selector(newTabAction), "t", target: self),
            item("New Window", #selector(newWindow), "n", target: self),
            item("Open Location", #selector(BrowserWindow.focusAddressBar), "l"),
            item("Close Tab", #selector(BrowserWindow.closeTab), "w"),
            item("Reopen Closed Tab", #selector(BrowserWindow.reopenClosedTab), "t", [.command, .shift]),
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
            item("Next Tab", #selector(BrowserWindow.selectNextTab), "]", [.command, .shift]),
            item("Previous Tab", #selector(BrowserWindow.selectPreviousTab), "[", [.command, .shift]),
            .separator(),
            item("Zoom In", #selector(BrowserWindow.zoomIn), "="),
            item("Zoom Out", #selector(BrowserWindow.zoomOut), "-"),
            item("Actual Size", #selector(BrowserWindow.zoomReset), "0"),
            .separator(),
            item("Keep Panel Up", #selector(togglePin), "p", [.command, .shift], target: self),
        ])
        submenu("Media", [
            item("Watch in mpv", #selector(BrowserWindow.watchInMpv), "m", [.command, .shift]),
            item("Download with yt-dlp (video)", #selector(BrowserWindow.downloadVideo), "d", [.command, .shift]),
            item("Download with yt-dlp (audio)", #selector(BrowserWindow.downloadAudio), "a", [.command, .shift]),
        ])
        NSApp.mainMenu = main
    }
}

/// KBROWSE_DEBUG=1: what the panel is doing, on stderr.
func debug(_ message: @autoclosure () -> String) {
    guard ProcessInfo.processInfo.environment["KBROWSE_DEBUG"] != nil else { return }
    FileHandle.standardError.write(Data("\(Date().timeIntervalSince1970) \(message())\n".utf8))
}

// MARK: - Main

let application = NSApplication.shared
let delegate = App()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
