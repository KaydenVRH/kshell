import Foundation

/// Canonical locations for kshell config and user scripts.
public enum KShellPaths {
    public static var configDirectory: URL {
        let environment = ProcessInfo.processInfo.environment
        let base: URL
        if let xdg = environment["XDG_CONFIG_HOME"], !xdg.isEmpty {
            base = URL(fileURLWithPath: xdg, isDirectory: true)
        } else {
            base = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".config", isDirectory: true)
        }
        return base.appendingPathComponent("kshell", isDirectory: true)
    }

    /// Where kshell keeps caches (artwork, metadata, media sidecars).
    public static var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
        return base.appendingPathComponent("kshell", isDirectory: true)
    }

    public static var configFile: URL {
        configDirectory.appendingPathComponent("config.toml")
    }

    /// Resolve `~`, absolute, or relative paths.
    ///
    /// A relative path is the user's own file in the config directory when
    /// there is one there, and otherwise what kshell ships (`resources`): so
    /// the example config can name `wallpapers/eclipse.png` or
    /// `scripts/widgets/now_playing.sh` and work wherever kshell is installed,
    /// and a file of the same name in `~/.config/kshell` overrides it.
    public static func resolve(_ path: String) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded)
        }
        let own = configDirectory.appendingPathComponent(expanded)
        if !FileManager.default.fileExists(atPath: own.path), let resources {
            let shipped = resources.appendingPathComponent(expanded)
            if FileManager.default.fileExists(atPath: shipped.path) { return shipped }
        }
        return own
    }

    /// What kshell ships alongside itself — the example config, its scripts,
    /// the themes' wallpapers — laid out as in the source tree: `config/`,
    /// `scripts/`, `wallpapers/`. Inside `kshell.app` that is
    /// `Contents/Resources`; run from a source checkout (`.build/…/kshell`), the
    /// checkout itself.
    public static let resources: URL? = {
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let real = Bundle.main.executableURL?.resolvingSymlinksInPath() ?? executable
        // kshell.app/Contents/MacOS/kshell → kshell.app/Contents/Resources
        let contents = real.deletingLastPathComponent().deletingLastPathComponent()
        if contents.lastPathComponent == "Contents" {
            return contents.appendingPathComponent("Resources", isDirectory: true)
        }
        // A source checkout: the directory holding Package.swift, above .build.
        var directory = real.deletingLastPathComponent()
        for _ in 0..<5 {
            if FileManager.default.fileExists(atPath: directory.appendingPathComponent("Package.swift").path) {
                return directory
            }
            directory.deleteLastPathComponent()
        }
        return nil
    }()

    /// Give a first run a config to start from: the example kshell ships,
    /// copied into place when there is none. Returns whether it did.
    @discardableResult
    public static func seedConfigIfNeeded() -> Bool {
        guard !FileManager.default.fileExists(atPath: configFile.path),
              let example = resources?.appendingPathComponent("config/config.example.toml"),
              FileManager.default.fileExists(atPath: example.path) else { return false }
        try? FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        return (try? FileManager.default.copyItem(at: example, to: configFile)) != nil
    }
}
