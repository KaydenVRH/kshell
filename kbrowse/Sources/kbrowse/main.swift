import AppKit
import WebKit

// kbrowse: a WebKit browser that lives in a kshell-style panel. uBO Lite
// through WebKit's web extension support, YouTube handed to mpv, downloads
// to ~/Downloads, kshell's theme followed live.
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
    var panel: BrowserWindow?
    var theme = KShellTheme.load()
    /// A pinned panel stays up when you click away.
    private var pinned = false
    private var ready = false
    private var pending: [URL] = []
    private var themeModified = KShellTheme.modified()
    /// AeroSpace's id for the window that had focus before the panel came up.
    private var previousFocus: String?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // URLs that arrive before launch finishes (the one that launched us).
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURLEvent(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.delegate = self
        buildMenu()
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.followTheme() }
        Task { @MainActor in
            await loadBlocker()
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

    /// Clicking the Dock icon brings the panel back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    /// Like kshell's panels, the panel goes away when you click elsewhere,
    /// unless it's pinned or playing a video full screen.
    func applicationDidResignActive(_ notification: Notification) {
        guard let panel, panel.window.isVisible, !pinned, !panel.isShowingFullscreenVideo else { return }
        panel.dismiss {}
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

    func togglePanel() {
        debug("toggle: visible=\(panel?.window.isVisible ?? false) active=\(NSApp.isActive) key=\(panel?.window.isKeyWindow ?? false)")
        guard let panel, panel.window.isVisible, NSApp.isActive || panel.window.isKeyWindow else {
            showPanel()
            return
        }
        // Up, but parked on another workspace (you switched away from it): fetch it.
        AeroSpace.isOnFocusedWorkspace(panel.window) { [weak self] here in
            debug("toggle: here=\(here.map(String.init) ?? "nil")")
            if here ?? true { self?.hidePanel() } else { self?.showPanel() }
        }
    }

    func showPanel(loading url: URL? = nil) {
        let fresh = panel == nil
        if fresh {
            let panel = BrowserWindow(app: self, configuration: makeConfiguration(), panel: true)
            self.panel = panel
            windows.append(panel)
            controller.didOpenWindow(panel)
            controller.didOpenTab(panel.tab)
            if url == nil { panel.loadStartPage() }
        }
        guard let panel else { return }
        if let url { panel.webView.load(URLRequest(url: url)) }
        if !panel.window.isVisible { panel.present() }
        debug("show: summoning \(panel.window.windowNumber)")
        AeroSpace.summon(panel.window) { [weak self] previous in
            debug("show: summoned, previous=\(previous ?? "nil") active=\(NSApp.isActive)")
            if let previous, !previous.isEmpty { self?.previousFocus = previous }
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
            panel.window.makeKeyAndOrderFront(nil)
        }
        if fresh && url == nil {
            panel.focusAddressBar(nil)
        } else if panel.window.firstResponder !== panel.addressBar.currentEditor() {
            panel.window.makeFirstResponder(panel.webView)
        }
    }

    /// Away, page and all, for next time. Focus goes back to where it was
    /// unless another kbrowse window is up.
    func hidePanel() {
        guard let panel, panel.window.isVisible else { return }
        debug("hide")
        panel.dismiss { [weak self] in
            debug("hide: dismissed, active=\(NSApp.isActive)")
            guard let self, NSApp.isActive,
                  !self.windows.contains(where: { !$0.isPanel && $0.window.isVisible }) else { return }
            if AeroSpace.path != nil {
                AeroSpace.refocus(previous: self.previousFocus, leaving: panel.window)
            } else {
                NSApp.hide(nil)
            }
        }
    }

    @objc func togglePin(_ sender: Any?) {
        pinned.toggle()
        panel?.window.level = pinned ? .normal : .floating
        panel?.say(pinned ? "Pinned: stays up when you click away (⌘⇧P to unpin)" : "Unpinned")
    }

    @objc func hidePanelAction(_ sender: Any?) { hidePanel() }

    // MARK: Theme

    private func followTheme() {
        let modified = KShellTheme.modified()
        guard modified != themeModified else { return }
        themeModified = modified
        let theme = KShellTheme.load()
        guard theme != self.theme else { return }
        self.theme = theme
        windows.forEach { $0.apply(theme) }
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

    @discardableResult
    func openWindow(url: URL?, configuration: WKWebViewConfiguration? = nil) -> BrowserWindow {
        let window = BrowserWindow(app: self, configuration: configuration ?? makeConfiguration(), panel: false)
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
        windows.first { $0.window.isKeyWindow } ?? panel ?? windows.last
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

    // MARK: Menu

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
            item("Hide Panel", #selector(hidePanelAction), "h", target: self),
            item("Quit kbrowse", #selector(NSApplication.terminate), "q"),
        ])
        submenu("File", [
            item("New Window", #selector(newWindow), "n", target: self),
            item("Open Location", #selector(BrowserWindow.focusAddressBar), "l"),
            item("Close", #selector(NSWindow.performClose), "w"),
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
