import AppKit
import KShellCore
import SwiftUI

let arguments = CommandLine.arguments

// The commands that only pass a message to the running shell (what keybinds
// run) must not become an application themselves: `NSApplication.shared`
// checks in with the WindowServer as an app carrying the shell's own bundle
// id, right as the shell is asking to take the keyboard — and the shell's
// panels came up without it.
let messaging: Set<String> = ["trigger", "clip", "clips", "reload", "notify", "notifications", "notification", "theme", "palette", "lyrics", "workspace", "move", "doctor", "setup",
                              "--version", "-v", "--help", "-h"]
if arguments.count < 2 || !messaging.contains(arguments[1]) {
    // `.accessory` = no Dock icon, no app menu — a background "shell" process.
    NSApplication.shared.setActivationPolicy(.accessory)
}

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

if arguments.count >= 2 {
    switch arguments[1] {
    case "--version", "-v":
        print("kshell \(KShellInfo.version)")
        exit(0)

    case "--help", "-h":
        print("""
        kshell \(KShellInfo.version) — a scriptable shell for macOS

        usage:
          kshell                              run the shell
          kshell trigger <event> [payload]    push an event into the running shell
          kshell reload                       reload the config
          kshell theme                        list configured themes
          kshell theme <name>                 apply a theme (kitty/nvim/kshell/wallpaper)
          kshell palette [picture]            the colours Chameleon would take from a picture
          kshell lyrics "Artist - Title" [s]  whether a song has words the music panel can show
                                              (default: the wallpaper now)
          kshell workspace <name>             switch aerospace workspace, animated
                                              (or next | prev | back-and-forth)
          kshell move <workspace>             send the focused window there, animated
          kshell setup [step]                 first-run setup: config, theme files, signing,
                                              permissions, AeroSpace — or one step:
                                              themes | signature | aerospace
          kshell doctor                       check everything kshell depends on
          kshell clip [seconds]               save the last stretch of the screen
                                              (what "jarvis, clip that" does)
          kshell clips [on | off | toggle]    how clips are doing, or pause/resume them
          kshell notify <title> [body]        post a notification to the shell
                                              [--app=NAME] [--bundle=ID] [--action=CMD]
          kshell notifications                open the notification centre
          kshell --diagnose                   print screen + system info
          kshell --version | --help
        """)
        exit(0)

    case "theme":
        let loader = ConfigLoader()
        let launcher = loader.config.themeLauncher
        let query = arguments.count >= 3 ? arguments[2] : ""

        guard !query.isEmpty else {
            guard !launcher.themes.isEmpty else {
                fail("kshell: no themes configured — add [[theme_launcher.themes]] to \(loader.path.path)")
            }
            for theme in launcher.themes {
                let mark = theme.name == loader.config.theme.name ? "*" : " "
                print("\(mark) \(theme.name)")
            }
            exit(0)
        }
        guard let theme = launcher.themes.first(where: { $0.name.lowercased() == query.lowercased() }) else {
            let names = launcher.themes.map(\.name).joined(separator: ", ")
            fail("kshell: unknown theme '\(query)' — available: \(names)")
        }
        let result = ThemeApplier.apply(theme, config: launcher)
        // Nudge the running shell so the bar re-colours right away.
        _ = IPCClient.send("config_reload")
        print("applied \(theme.name) → \(result.changed.joined(separator: ", "))")
        if !result.failed.isEmpty {
            FileHandle.standardError.write(Data("kshell: could not update: \(result.failed.joined(separator: ", "))\n".utf8))
        }
        exit(0)

    case "lyrics":
        // `kshell lyrics "Artist - Title" [seconds]`: look a song's words up
        // the way the music panel does, and say what was found (the words
        // themselves are for the panel).
        guard arguments.count >= 3 else { fail("usage: kshell lyrics \"Artist - Title\" [length in seconds]") }
        let (artist, title) = MusicLyrics.split(arguments[2], fallbackArtist: "")
        let length = arguments.count >= 4 ? Double(arguments[3]) ?? 0 : 0
        let song = MusicLyrics.Song(title: title, artist: artist, album: "", duration: length, offset: 0,
                                    file: nil, key: "cli:" + arguments[2] + "|\(Int(length))")
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            if let found = await MusicLyrics.find(song) {
                let first = found.lines.first { $0.time != nil }?.time
                print("\(found.synced ? "synced" : "plain") lyrics from \(found.source), \(found.lines.count) lines"
                      + (first.map { String(format: ", the first at %d:%02d", Int($0) / 60, Int($0) % 60) } ?? ""))
            } else {
                print("no lyrics for \(artist.isEmpty ? "" : artist + " – ")\(title)")
            }
            done.signal()
        }
        done.wait()
        exit(0)

    case "palette":
        let launcher = ConfigLoader().config.themeLauncher
        let picture = arguments.count >= 3 ? URL(fileURLWithPath: (arguments[2] as NSString).expandingTildeInPath)
            : Chameleon.currentWallpaper(config: launcher)
        guard let picture, let palette = WallpaperColours.palette(for: picture) else {
            fail("kshell: could not read the colours of \(picture?.path ?? "the wallpaper")")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(picture.path)
        print(String(data: (try? encoder.encode(palette)) ?? Data(), encoding: .utf8) ?? "")
        exit(0)

    case "notify":
        // `kshell notify "Title" "Body"`, with optional `--app=`, `--action=`
        // and `--tone=` anywhere in the arguments. The payload is JSON so the
        // body may contain the `|` the old one-line form uses as a separator.
        var title: String?
        var body = ""
        var app: String?
        var bundle: String?
        var action: String?
        var tone: String?

        for argument in arguments.dropFirst(2) {
            if argument.hasPrefix("--app=") {
                app = String(argument.dropFirst("--app=".count))
            } else if argument.hasPrefix("--bundle=") {
                bundle = String(argument.dropFirst("--bundle=".count))
            } else if argument.hasPrefix("--action=") {
                action = String(argument.dropFirst("--action=".count))
            } else if argument.hasPrefix("--tone=") {
                tone = String(argument.dropFirst("--tone=".count))
            } else if title == nil {
                title = argument
            } else if body.isEmpty {
                body = argument
            } else {
                body += " " + argument
            }
        }

        guard let title, !title.isEmpty else {
            fail("usage: kshell notify <title> [body] [--app=NAME] [--bundle=ID] [--action=COMMAND] [--tone=info|success|warning|error]")
        }
        var payload: [String: Any] = ["title": title, "body": body]
        if let app { payload["app"] = app }
        if let bundle { payload["bundle"] = bundle }
        if let action { payload["action"] = action }
        if let tone { payload["tone"] = tone }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else {
            fail("kshell: could not encode the notification")
        }
        guard IPCClient.send("notify " + json) else {
            fail("kshell: no running instance — is the kshell bar running?", code: 1)
        }
        exit(0)

    case "notifications", "notification":
        guard IPCClient.send("notification_center_open") else {
            fail("kshell: no running instance — is the kshell bar running?", code: 1)
        }
        exit(0)

    case "trigger":
        let line = arguments.dropFirst(2).joined(separator: " ")
        guard !line.isEmpty else { fail("usage: kshell trigger <event> [payload]") }
        guard IPCClient.send(line) else {
            fail("kshell: no running instance to receive '\(line)' — is the kshell bar running?", code: 1)
        }
        exit(0)

    case "clip":
        let seconds = arguments.count >= 3 ? arguments[2] : ""
        if !seconds.isEmpty, Double(seconds) == nil { fail("usage: kshell clip [seconds]") }
        guard IPCClient.send(("clip " + seconds).trimmingCharacters(in: .whitespaces)) else {
            fail("kshell: no running instance — is the kshell bar running?", code: 1)
        }
        exit(0)

    case "clips":
        if arguments.count >= 3 {
            guard ["on", "off", "toggle"].contains(arguments[2]) else { fail("usage: kshell clips [on | off | toggle]") }
            guard IPCClient.send("clips_" + arguments[2]) else {
                fail("kshell: no running instance — is the kshell bar running?", code: 1)
            }
            exit(0)
        }
        guard let status = IPCClient.ask("clips") else {
            fail("kshell: no running instance — is the kshell bar running?", code: 1)
        }
        print(status, terminator: "")
        exit(0)

    case "workspace":
        guard arguments.count == 3 else { fail("usage: kshell workspace <name|next|prev|back-and-forth>") }
        // Bound to the workspace keys: with no shell to animate it, switch
        // anyway rather than leave the keys dead.
        if !IPCClient.send("workspace " + arguments[2]) {
            AeroSpace.run(AeroSpace.command(for: arguments[2]))
        }
        exit(0)

    case "doctor":
        print(Doctor.report())
        exit(0)

    case "setup":
        Setup.run(only: arguments.count >= 3 ? arguments[2] : nil)
        exit(0)

    case "move":
        guard arguments.count == 3 else { fail("usage: kshell move <workspace>") }
        if !IPCClient.send("workspace_move " + arguments[2]) {
            AeroSpace.run(["move-node-to-workspace", arguments[2]])
        }
        exit(0)

    case "reload":
        guard IPCClient.send("config_reload") else {
            fail("kshell: no running instance — is the kshell bar running?", code: 1)
        }
        exit(0)

    default:
        break
    }
}

if arguments.contains("--diagnose") {
    let config = BarConfig()
    let viewModel = BarViewModel(config: ShellConfig())
    for screen in NSScreen.screens {
        let notch = BarPanel.notchWidth(for: screen, config: config)
        let panel = BarPanel(screen: screen, appearance: config, viewModel: viewModel)
        print("""
        screen      : \(screen.localizedName)
        frame       : \(screen.frame)
        visibleFrame: \(screen.visibleFrame)
        safeTop     : \(screen.safeAreaInsets.top)
        auxTopLeft  : \(String(describing: screen.auxiliaryTopLeftArea))
        auxTopRight : \(String(describing: screen.auxiliaryTopRightArea))
        notchWidth  : \(notch)
        panel.frame : \(panel.frame)   (top=\(panel.frame.maxY) vs screen top=\(screen.frame.maxY))
        """)
    }
    let audio = SystemAudio.defaultOutput()
    let battery = SystemMetrics.battery()
    print("""

    --- system ---
    volume  : \(Int((audio.volume * 100).rounded()))% muted=\(audio.muted)
    battery : \(battery.present ? "\(battery.percent)% charging=\(battery.charging)" : "none")
    ram     : \(Int((SystemMetrics.memoryUsage() * 100).rounded()))%
    """)

    let loaded = ConfigLoader().config
    let scriptsDirectory = KShellPaths.resolve(loaded.scriptDirectory)
    print("""

    --- launchers ---
    scripts     : \(scriptsDirectory.path) -> \(ScriptCatalog.load(directory: scriptsDirectory).count)
    """)
    for directory in loaded.wallpaperDirectories.map({ KShellPaths.resolve($0) }) {
        let items = WallpaperCatalog.load(directories: [directory])
        let names = items.map(\.name).joined(separator: ", ")
        print("wallpapers  : \(directory.path) -> \(items.count) [\(names)]")
    }
    exit(0)
}

if let index = arguments.firstIndex(of: "--render") {
    let path = arguments.count > index + 1 ? arguments[index + 1] : "/tmp/kshell.png"
    // `--config config.example.toml`: another config than the one in use
    var configPath = ConfigLoader.defaultPath
    if let at = arguments.firstIndex(of: "--config"), arguments.count > at + 1 {
        configPath = URL(fileURLWithPath: arguments[at + 1])
    }
    let loader = ConfigLoader(path: configPath)
    var config = loader.config
    // `--theme Neon`: in another theme's colours and trim
    if let at = arguments.firstIndex(of: "--theme"), arguments.count > at + 1,
       let worn = MenuPicture.wearing(arguments[at + 1], config) {
        config = worn
    }
    let viewModel = BarViewModel(config: config)
    guard let screen = NSScreen.main ?? NSScreen.screens.first else { exit(1) }
    // `--style pills`: render the bar cut another way
    if let at = arguments.firstIndex(of: "--style"), arguments.count > at + 1,
       let style = BarStyle(rawValue: arguments[at + 1]) {
        viewModel.tryOn(style)
    }
    // `--hover cpu`: that widget as if under the pointer
    if let at = arguments.firstIndex(of: "--hover"), arguments.count > at + 1 {
        BarPreview.hovering = arguments[at + 1]
    }
    let appearance = viewModel.appearance
    let renderHeight = arguments.count > index + 2
        ? (Double(arguments[index + 2]) ?? appearance.height)
        : appearance.height
    let size = NSSize(
        width: screen.frame.width - appearance.marginX * 2,
        height: renderHeight
    )
    let notch = BarPanel.notchWidth(for: screen, config: appearance)
    // Fill empty labels with representative text so the render reflects real widths.
    func sampleLabel(for runtime: WidgetRuntime) -> String? {
        let spec = runtime.model.spec
        switch spec.type {
        case "clock":     return "Fri 5:30 PM"
        case "cpu":       return "5%"
        case "ram":       return "95%"
        case "battery":   return "100%"
        case "volume":    return "69%"
        case "wifi":      return nil
        case "bluetooth": return "off"
        case "js":        return "main"
        case "front_app": return "kitty"
        case "now_playing": return "Artist — Title"
        case "script":
            let command = spec.string("command") ?? ""
            if command.contains("now_playing") { return "Artist — Title" }
            return "0"
        default:
            return nil
        }
    }
    for runtime in viewModel.left + viewModel.center + viewModel.right {
        if runtime.model.label.isEmpty, let label = sampleLabel(for: runtime) {
            runtime.model.label = label
        }
    }
    let host = NSHostingView(rootView: BarView(viewModel: viewModel, notchWidth: notch))
    host.frame = NSRect(origin: .zero, size: size)
    // let the styles that measure their widgets settle before the picture
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    for _ in 0..<6 {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(1) }
    host.cacheDisplay(in: host.bounds, to: rep)
    if let data = rep.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: path))
        print("wrote \(path) (\(Int(size.width))x\(Int(size.height)), notch=\(Int(notch)))")
    }
    exit(0)
}

// `--render-menu kit out.png [--theme Eclipse] [--after 1.6] [--backdrop still.png]
// [--config config.example.toml]`:
// a menu, drawn without opening it.
if let index = arguments.firstIndex(of: "--render-menu"), arguments.count > index + 2 {
    func option(_ name: String) -> String? {
        arguments.firstIndex(of: name).flatMap { arguments.count > $0 + 1 ? arguments[$0 + 1] : nil }
    }
    // another config than the one in use: config.example.toml, for a theme not in yours
    var config = option("--config").map { ConfigLoader(path: URL(fileURLWithPath: $0)).config } ?? ConfigLoader().config
    if let theme = option("--theme") {
        guard let worn = MenuPicture.wearing(theme, config) else {
            print("no theme called \(theme)")
            exit(1)
        }
        config = worn
    }
    let path = arguments[index + 2]
    let ok = MenuPicture.render(arguments[index + 1], to: URL(fileURLWithPath: path), config: config,
                                after: option("--after").flatMap(Double.init) ?? 1.6,
                                backdrop: option("--backdrop").map { URL(fileURLWithPath: $0) })
    print(ok ? "wrote \(path)" : "menus: \(MenuPicture.names.joined(separator: ", "))")
    exit(ok ? 0 : 1)
}

// `--render-bar-lyric out.png`: the bar's lyric line at points through a line.
if let index = arguments.firstIndex(of: "--render-bar-lyric"), arguments.count > index + 1 {
    let ok = BarLyricPicture.render(to: URL(fileURLWithPath: arguments[index + 1]), progress: [0, 0.15, 0.4, 0.7, 1])
    print(ok ? "wrote \(arguments[index + 1])" : "couldn't draw it")
    exit(ok ? 0 : 1)
}

// `--render-lyrics out.png "Artist - Title" seconds`: the music panel's
// lyrics tab, as it looks that far into the song.
if let index = arguments.firstIndex(of: "--render-lyrics"), arguments.count > index + 3 {
    let ok = LyricsPicture.render(to: URL(fileURLWithPath: arguments[index + 1]), song: arguments[index + 2],
                                  at: Double(arguments[index + 3]) ?? 0)
    print(ok ? "wrote \(arguments[index + 1])" : "no lyrics for \(arguments[index + 2])")
    exit(ok ? 0 : 1)
}

if arguments.contains("--glyphs") {
    let font = NSFont(name: "Hack Nerd Font", size: 16) ?? NSFont.systemFont(ofSize: 16)
    let checks: [(String, UInt32)] = [
        ("apple", 0xF8FF), ("chevron", 0xF054), ("music", 0xF001), ("clock", 0xF017),
        ("volume-off", 0xF026), ("volume-down", 0xF027), ("volume-up", 0xF028),
        ("battery-full", 0xF240), ("battery-empty", 0xF244), ("bolt", 0xF0E7),
        ("microchip", 0xF2DB), ("memory", 0xF538), ("ram-efc1", 0xEFC1),
        ("server", 0xF233), ("database", 0xF1C0), ("hdd", 0xF0A0), ("sdcard", 0xF7C2),
        ("wifi", 0xF1EB), ("wifi-off-f05e", 0xF05E),
        ("bluetooth-b", 0xF293), ("bluetooth", 0xF294),
        ("beer", 0xF0FC), ("code-fork", 0xF126), ("chevron-default-ea9c", 0xEA9C),
    ]
    for (name, codepoint) in checks {
        var characters = [UniChar](repeating: 0, count: 1)
        characters[0] = UniChar(codepoint)
        var glyphs = [CGGlyph](repeating: 0, count: 1)
        let found = CTFontGetGlyphsForCharacters(font as CTFont, &characters, &glyphs, 1)
        let ok = found && glyphs[0] != 0
        print("\(ok ? "OK  " : "MISS")  U+\(String(codepoint, radix: 16, uppercase: true))  \(name)")
    }
    exit(0)
}

if arguments.contains("--icons") {
    let codepoints: [UInt32] = [
        0xF8FF, 0xF054, 0xF001, 0xF017, 0xF026, 0xF027, 0xF028,
        0xF240, 0xF244, 0xF0E7, 0xF2DB, 0xEFC1, 0xF1EB, 0xF293, 0xF294, 0xF0FC, 0xF126,
    ]
    let glyphs = codepoints
        .compactMap { UnicodeScalar($0) }
        .map(String.init)
        .joined(separator: "  ")
    let view = Text(verbatim: glyphs)
        .font(.custom("Hack Nerd Font", size: 44))
        .foregroundColor(.white)
        .padding(24)
        .background(Color.black)
    let host = NSHostingView(rootView: view)
    host.frame = NSRect(x: 0, y: 0, width: CGFloat(codepoints.count) * 60 + 48, height: 110)
    if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
        host.cacheDisplay(in: host.bounds, to: rep)
        if let data = rep.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) {
            let path = "/tmp/kshell-icons.png"
            try? data.write(to: URL(fileURLWithPath: path))
            print("wrote \(path)")
        }
    }
    exit(0)
}

if arguments.contains("--render-icons") {
    // Diagnostic: Nerd Font glyphs have ink wider than the font's advance, so
    // SwiftUI clips them to the text's layout box. Draw a variants x glyphs grid
    // and count ink per cell to find the smallest fix at the bar's real size.
    let size: CGFloat = arguments.count > 2 ? (Double(arguments[2]).map { CGFloat($0) } ?? 19) : 19
    let glyphs: [(String, UInt32)] = [
        ("apple", 0xf8ff), ("cpu", 0xf4bc), ("ram", 0xf0c9), ("clock", 0xf43a),
        ("brew", 0xf487), ("music", 0xf001), ("volume", 0xf028), ("wifi", 0xf1eb),
        ("bt", 0xf293),
    ]
    let font = "Hack Nerd Font"
    func glyph(_ code: UInt32) -> String {
        guard let scalar = UnicodeScalar(code) else { return "?" }
        return String(Character(scalar))
    }
    let cell: CGFloat = 30

    @ViewBuilder
    func variant<V: View>(_ text: V, _ kind: Int) -> some View {
        if kind == 0 {
            text.fixedSize()                                   // bar's current recipe
        } else if kind == 1 {
            text.fixedSize().padding(.trailing, size * 0.05)
        } else if kind == 2 {
            text.fixedSize().padding(.trailing, size * 0.10)
        } else if kind == 3 {
            text.fixedSize().padding(.trailing, size * 0.15)
        } else if kind == 4 {
            text.fixedSize().padding(.horizontal, size * 0.06)
        } else {
            text                                               // no fixedSize
        }
    }

    let view = VStack(alignment: .leading, spacing: 2) {
        ForEach(0..<6, id: \.self) { kind in
            HStack(spacing: 0) {
                Text("v\(kind)")
                    .font(.system(size: 9))
                    .foregroundColor(.yellow)
                    .frame(width: 22, alignment: .leading)
                ForEach(glyphs, id: \.0) { _, code in
                    variant(Text(glyph(code)).font(.custom(font, size: size)).lineLimit(1), kind)
                        .frame(width: cell, height: cell)
                        .background(Color.black)
                }
            }
        }
    }
    .padding(10)
    .background(Color.black)
    let hostSize = NSSize(width: cell * CGFloat(glyphs.count) + 42, height: cell * 6 + 20)
    let host = NSHostingView(rootView: view)
    host.frame = NSRect(origin: .zero, size: hostSize)
    host.layoutSubtreeIfNeeded()
    host.displayIfNeeded()
    if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
        host.cacheDisplay(in: host.bounds, to: rep)
        if let data = rep.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: "/tmp/kshell-icons.png"))
            print("wrote /tmp/kshell-icons.png (size \(size)pt)")
        }
    }
    exit(0)
}

if arguments.contains("--render-sheet") {
    let size = NSSize(width: 560, height: 340)
    // Three sheets exactly like the launchers draw them: fill + 1px stroke,
    // clipped to the shape — so the corners can be checked at high zoom.
    let view = VStack(spacing: 20) {
        ForEach([SheetShape.Corners.top, .leading, .trailing], id: \.rawValue) { corners in
            let shape = SheetShape(radius: 34, corners: corners)
            ZStack {
                Color(red: 0.10, green: 0.10, blue: 0.12)
                Color(red: 0.55, green: 0.1, blue: 0.7)
                    .clipShape(shape)
                    .overlay(shape.stroke(Color(red: 1, green: 0.16, blue: 0.52), lineWidth: 1))
                    .clipShape(shape)
            }
            .frame(width: size.width, height: 90)
        }
    }
    .padding(20)
    .background(Color.black)
    .frame(width: size.width + 40, height: 3 * 110 + 40)
    let host = NSHostingView(rootView: view)
    let hostSize = NSSize(width: size.width + 40, height: 3 * 110 + 40)
    host.frame = NSRect(origin: .zero, size: hostSize)
    if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
        host.cacheDisplay(in: host.bounds, to: rep)
        if let data = rep.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) {
            let path = "/tmp/kshell-sheet.png"
            try? data.write(to: URL(fileURLWithPath: path))
            print("wrote \(path)")
        }
    }
    exit(0)
}

// Refuse to start a second instance (a stale one would leave the socket orphaned).
if IPCClient.isInstanceRunning() {
    FileHandle.standardError.write(Data("kshell: already running\n".utf8))
    exit(0)
}

// A Homebrew upgrade rebuilds kshell signed ad hoc; sign it again with this
// Mac's certificate before macOS sees it without its permissions.
Signing.resignAndRelaunchIfNeeded()
if KShellPaths.seedConfigIfNeeded() {
    FileHandle.standardError.write(Data("kshell: wrote a starter config to \(KShellPaths.configFile.path)\n".utf8))
}

let controller = AppController()
controller.start()

// Clean up the socket on exit so triggers never hit a stale socket.
var signalSources: [DispatchSourceSignal] = []
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    source.setEventHandler {
        controller.stop()
        exit(0)
    }
    source.resume()
    signalSources.append(source)
}

NSApplication.shared.run()
