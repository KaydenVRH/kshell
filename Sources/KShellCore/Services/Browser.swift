import AppKit

/// kbrowse, the browser in `kbrowse/`. It is an app of its own that shows
/// itself as a panel; kshell only tells it what to do, through its
/// `kbrowse://` URLs, which launch it when it isn't running. Inside kshell,
/// every restart would close your pages and stop your video.
enum Browser {
    /// `toggle`, `show` or `hide`.
    static func send(_ command: String, url: String? = nil) {
        var components = URLComponents()
        components.scheme = "kbrowse"
        components.host = command
        if let url { components.queryItems = [URLQueryItem(name: "url", value: url)] }
        guard let link = components.url else { return }
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: link) else {
            FileHandle.standardError.write(Data("kshell: kbrowse isn't installed (kbrowse/scripts/bundle.sh --install)\n".utf8))
            return
        }
        // The browser takes the screen, so a menu that's open goes.
        if command != "hide" { OpenMenu.closeAll() }
        // kbrowse takes focus itself, once it has moved its panel to this
        // workspace: activated first, AeroSpace would switch to the panel's old one.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.open([link], withApplicationAt: app, configuration: configuration)
    }

    /// The panel, on `payload` (an address or a search) when there is one.
    static func open(_ payload: String) {
        let text = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        send("open", url: text.isEmpty ? nil : text)
    }
}
