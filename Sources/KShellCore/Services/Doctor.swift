import AppKit
import ApplicationServices
import AVFoundation
import EventKit
import Speech

/// `kshell doctor`: everything kshell depends on, checked and explained.
public enum Doctor {
    enum Mark: String {
        case ok = "✓", missing = "✗", optional = "–"
    }

    struct Line {
        let mark: Mark
        let title: String
        let detail: String
    }

    // MARK: - Asked of the running shell

    /// What only the running shell can say about itself: macOS answers a
    /// permission check for the process that asks, so `kshell doctor` in a
    /// terminal would get the terminal's answers. `key=value` lines.
    public static func selfReport() -> String {
        var lines = [
            "screen_recording=\(CGPreflightScreenCaptureAccess())",
            "accessibility=\(AXIsProcessTrusted())",
            "calendar=\(EKEventStore.authorizationStatus(for: .event) == .fullAccess)",
            "microphone=\(AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)",
            "speech=\(SFSpeechRecognizer.authorizationStatus() == .authorized)",
            "executable=\(Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? CommandLine.arguments[0])",
        ]
        if let app = Signing.bundle { lines.append("bundle=\(app.path)") }
        return lines.joined(separator: "\n")
    }

    /// Ask for the permissions macOS will only grant on request, from the
    /// running shell so that it is kshell that appears in System Settings.
    public static func requestPermissions() {
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        if !AXIsProcessTrusted() {
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        }
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            EKEventStore().requestFullAccessToEvents { _, _ in }
        }
    }

    // MARK: - The report

    public static func report() -> String {
        var sections: [(String, [Line])] = []

        var shell: [Line] = []
        let running = IPCClient.isInstanceRunning()
        shell.append(Line(mark: running ? .ok : .missing, title: "kshell \(KShellInfo.version)",
                          detail: running ? "running" : "not running — start it (`brew services start kshell`, or run `kshell`)"))
        let config = KShellPaths.configFile
        if FileManager.default.fileExists(atPath: config.path) {
            let text = (try? String(contentsOf: config, encoding: .utf8)) ?? ""
            do {
                _ = try ShellConfig.parse(toml: text)
                shell.append(Line(mark: .ok, title: "config", detail: config.path))
            } catch {
                shell.append(Line(mark: .missing, title: "config", detail: "\(config.path) doesn't parse: \(error)"))
            }
        } else {
            shell.append(Line(mark: .missing, title: "config", detail: "none yet — `kshell setup` writes a starter one"))
        }
        shell.append(Line(mark: KShellPaths.resources == nil ? .missing : .ok, title: "resources",
                          detail: KShellPaths.resources?.path ?? "not found: the example config, scripts and theme wallpapers"))
        sections.append(("kshell", shell))

        var permissions: [Line] = []
        let answers = IPCClient.ask("doctor").map(parse) ?? [:]
        let signed = (answers["bundle"] ?? answers["executable"]).map { Signing.signer(of: URL(fileURLWithPath: $0)) ?? "unsigned" }
        if answers.isEmpty {
            permissions.append(Line(mark: .optional, title: "permissions", detail: "start kshell to check them"))
        } else {
            for (key, title, why) in [
                ("screen_recording", "Screen Recording", "animated workspace switches"),
                ("accessibility", "Accessibility", "pasting from the clipboard history, and the volume keys (no macOS HUD)"),
                ("calendar", "Calendar", "today's events on the dashboard"),
            ] {
                let granted = answers[key] == "true"
                permissions.append(Line(mark: granted ? .ok : .missing, title: title,
                                        detail: granted ? why : "\(why) — `kshell setup` asks for it"))
            }
        }
        if !answers.isEmpty {
            // only clips use these, and they ask for them when turned on
            for (key, title) in [("microphone", "Microphone"), ("speech", "Speech Recognition")] {
                let granted = answers[key] == "true"
                permissions.append(Line(mark: granted ? .ok : .optional, title: title,
                                        detail: granted ? "hearing \"jarvis, clip that\" for clips"
                                            : "only for voice clips — `[clips] enabled = true` asks for it"))
            }
        }
        if let signed {
            let stable = signed != "adhoc" && signed != "unsigned"
            permissions.append(Line(mark: stable ? .ok : .missing, title: "signature",
                                    detail: stable ? "\(signed): permissions survive upgrades"
                                        : "\(signed): every upgrade loses the permissions — `kshell setup` fixes it"))
        }
        sections.append(("permissions", permissions))

        var aerospace: [Line] = []
        if AeroSpace.executable == nil {
            aerospace.append(Line(mark: .missing, title: "AeroSpace", detail:
                "not installed — `brew install --cask nikitabobko/tap/aerospace`; the workspaces, switches and moves need it"))
        } else {
            let answering = AeroSpace.run(["list-workspaces", "--focused"], timeout: 2).map { !$0.isEmpty } ?? false
            aerospace.append(Line(mark: answering ? .ok : .missing, title: "AeroSpace",
                                  detail: answering ? "running" : "installed but not answering — is it running?"))
            let config = AeroSpaceConfig.read()
            for check in AeroSpaceConfig.checks {
                let present = config.map { check.isPresent($0) } ?? false
                aerospace.append(Line(mark: present ? .ok : .missing, title: check.title,
                                      detail: present ? check.why : "\(check.why) — `kshell setup aerospace` shows the lines"))
            }
        }
        sections.append(("AeroSpace", aerospace))

        var tools: [Line] = []
        for (name, why) in [
            ("lwp", "live shader wallpapers, and live wallpapers behind workspace switches"),
            ("nowplaying-cli", "what's playing in other apps"),
            ("yt-dlp", "searching and downloading music"),
            ("ffmpeg", "converting downloaded music"),
            ("borders", "window borders in the theme's colours"),
            ("termusic", "the media centre's termusic controls"),
            ("grpcurl", "talking to termusic"),
            ("jq", "reading termusic's answers"),
        ] {
            let path = which(name)
            tools.append(Line(mark: path == nil ? .optional : .ok, title: name, detail: path.map { _ in why } ?? "not installed: \(why)"))
        }
        let font = NSFont(name: "Hack Nerd Font", size: 12) != nil
        tools.append(Line(mark: font ? .ok : .optional, title: "Hack Nerd Font",
                          detail: font ? "the bar's icons" : "not installed: the bar's icons — `brew install --cask font-hack-nerd-font`"))
        sections.append(("optional", tools))

        return sections.map { title, lines in
            ([title] + lines.map { "  \($0.mark.rawValue) \($0.title.padding(toLength: 22, withPad: " ", startingAt: 0)) \($0.detail)" })
                .joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    static func parse(_ answer: String) -> [String: String] {
        var map: [String: String] = [:]
        for line in answer.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2 { map[String(parts[0])] = String(parts[1]) }
        }
        return map
    }

    /// A tool on the PATH, or in Homebrew's prefix when launched without it.
    static func which(_ name: String) -> String? {
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "") + ":/opt/homebrew/bin:/usr/local/bin"
        return path.split(separator: ":").map { "\($0)/\(name)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

/// What kshell needs from AeroSpace's config, and the lines that provide it.
public enum AeroSpaceConfig {
    struct Check {
        let title: String
        let why: String
        let isPresent: (String) -> Bool
    }

    static let checks = [
        Check(title: "workspace events", why: "the bar's workspaces follow focus at once") {
            $0.contains("kshell trigger aerospace_workspace_change")
        },
        Check(title: "workspace keys", why: "alt-<n> switches animate") { $0.contains("kshell workspace") },
        Check(title: "move keys", why: "alt-shift-<n> moves animate") { $0.contains("kshell move") },
    ]

    /// AeroSpace reads the first of these that exists.
    static var paths: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map { URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".config")
        return [home.appendingPathComponent(".aerospace.toml"), xdg.appendingPathComponent("aerospace/aerospace.toml")]
    }

    static func read() -> String? {
        paths.lazy.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.first
    }

    static var menus: [(String, String)] { builtInMenus + AddOns.all.flatMap(\.keys) }

    private static let builtInMenus = [
        ("alt-r", "app_launcher_toggle"), ("alt-s", "script_launcher_toggle"), ("alt-v", "clipboard_toggle"),
        ("alt-d", "dashboard_toggle"), ("alt-c", "claude_toggle"), ("alt-t", "theme_launcher_toggle"),
        ("alt-w", "wallpaper_launcher_toggle"), ("alt-a", "music_launcher_toggle"), ("alt-n", "notification_center_toggle"),
        ("alt-x", "power_menu_toggle"), ("alt-b", "border_toggle"), ("alt-shift-a", "animations_toggle"), ("alt-shift-b", "bluetooth_menu_toggle"),
        ("alt-p", "widget_toggle now_playing"), ("alt-o", "browser_toggle"),
        ("alt-shift-m", "music_play_pause"), ("alt-ctrl-m", "music_next"), ("alt-ctrl-shift-m", "music_previous"),
    ]

    /// The lines to add, with `kshell` as this install's own path.
    public static func snippet(kshell: String) -> String {
        """
        # kshell: the bar follows workspace focus at once
        exec-on-workspace-change = ['/bin/bash', '-c',
            '\(kshell) trigger aerospace_workspace_change FOCUSED_WORKSPACE=$AEROSPACE_FOCUSED_WORKSPACE'
        ]

        [mode.main.binding]
        # kshell: animated switches and moves (it runs aerospace itself if kshell isn't running)
        \((1...9).map { "alt-\($0) = 'exec-and-forget \(kshell) workspace \($0)'" }.joined(separator: "\n"))
        \((1...9).map { "alt-shift-\($0) = 'exec-and-forget \(kshell) move \($0)'" }.joined(separator: "\n"))
        alt-tab = 'exec-and-forget \(kshell) workspace back-and-forth'

        # kshell's menus — keep the ones you want
        \(menus.map { "\($0.0) = 'exec-and-forget \(kshell) trigger \($0.1)'" }.joined(separator: "\n"))
        """
    }
}
