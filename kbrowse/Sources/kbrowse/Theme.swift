import AppKit

/// kshell's active theme: the colours of the `[theme]` table in kshell's
/// config (the theme switcher rewrites that table) and the bar's font.
struct KShellTheme: Equatable {
    var accent = NSColor(srgbRed: 0.82, green: 0.82, blue: 0.82, alpha: 1)
    var foreground = NSColor(srgbRed: 0.88, green: 0.88, blue: 0.88, alpha: 1)
    var dim = NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1)
    var background = NSColor(srgbRed: 0.05, green: 0.05, blue: 0.06, alpha: 0.75)
    var fontName: String?

    static var file: URL {
        let config = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config")
        return config.appendingPathComponent("kshell/config.toml")
    }

    static func modified() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.resolvingSymlinksInPath().path))?[.modificationDate] as? Date
    }

    func font(_ size: CGFloat) -> NSFont {
        fontName.flatMap { NSFont(name: $0, size: size) } ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// Dark themes get dark pages (`prefers-color-scheme`) and dark controls.
    var isDark: Bool {
        guard let c = background.usingColorSpace(.sRGB) else { return true }
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent < 0.5
    }

    /// The background without its transparency, for behind the page.
    var solidBackground: NSColor { background.withAlphaComponent(1) }

    /// Only the flat `key = "value"` lines of `[theme]` and `[bar]` matter, so
    /// this reads those rather than all of TOML.
    static func load() -> KShellTheme {
        var theme = KShellTheme()
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return theme }
        var section = ""
        var values: [String: String] = [:]
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                section = line.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                continue
            }
            guard section == "theme" || section == "bar", let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces)
            let rest = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            guard rest.hasPrefix("\""), let end = rest.dropFirst().firstIndex(of: "\"") else { continue }
            values[section + "." + key] = String(rest[rest.index(after: rest.startIndex)..<end])
        }
        if let c = values["theme.accent"].flatMap(color) { theme.accent = c }
        if let c = values["theme.foreground"].flatMap(color) { theme.foreground = c }
        if let c = (values["theme.dim"] ?? values["theme.foreground"]).flatMap(color) { theme.dim = c }
        if let c = values["theme.background"].flatMap(color) { theme.background = c }
        theme.fontName = values["bar.font"]
        return theme
    }

    /// kshell's colour forms: "#RRGGBB", "#RRGGBBAA" (alpha last) and
    /// "0xAARRGGBB" (alpha first).
    static func color(_ text: String) -> NSColor? {
        var hex = text.trimmingCharacters(in: .whitespaces)
        var alphaFirst = false
        if hex.hasPrefix("#") {
            hex.removeFirst()
        } else if hex.lowercased().hasPrefix("0x") {
            hex.removeFirst(2)
            alphaFirst = true
        } else {
            return nil
        }
        guard hex.count == 6 || hex.count == 8, var value = UInt64(hex, radix: 16) else { return nil }
        var alpha: UInt64 = 255
        if hex.count == 8 {
            if alphaFirst {
                alpha = value >> 24
                value &= 0xFFFFFF
            } else {
                alpha = value & 0xFF
                value >>= 8
            }
        }
        return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                       green: CGFloat((value >> 8) & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255,
                       alpha: CGFloat(alpha) / 255)
    }
}
