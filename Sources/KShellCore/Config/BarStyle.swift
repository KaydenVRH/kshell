import AppKit
import Foundation

/// How the bar is cut (`[bar] style`). The widgets are the same in every one;
/// what changes is the shape they sit on and where it sits.
///
/// `strip`, `plate` and `float` are one piece of glass cut by the bar's own
/// window. The rest draw their glass themselves, shaped to the widgets: the
/// split halves, the pills, the notch's wings and the dock follow what's in
/// them, and `bare` has none at all.
public enum BarStyle: String, CaseIterable, Codable, Sendable {
    case strip, plate, float, split, pills, notch, bare, dock

    public var title: String {
        switch self {
        case .strip: "Strip"
        case .plate: "Plate"
        case .float: "Float"
        case .split: "Split"
        case .pills: "Pills"
        case .notch: "Notch"
        case .bare: "Bare"
        case .dock: "Dock"
        }
    }

    public var blurb: String {
        switch self {
        case .strip: "edge to edge across the top: the classic"
        case .plate: "cut like the theme's panels, hanging from the edge"
        case .float: "a rounded bar floating clear of the notch"
        case .split: "two halves, one each side of the notch"
        case .pills: "every widget its own little island of glass"
        case .notch: "wings grown out of the notch, black as it is"
        case .bare: "no bar at all, just the widgets over a soft shade"
        case .dock: "one rounded bar along the bottom, hugging its widgets"
        }
    }

    /// Nothing of the bar ever sits under the notch.
    public var clearsNotch: Bool {
        switch self {
        case .float, .split, .pills, .dock: true
        default: false
        }
    }

    /// The glass is drawn by the bar's view, shaped to its widgets, rather
    /// than by its window.
    var drawsOwnGlass: Bool {
        switch self {
        case .split, .pills, .notch, .bare, .dock: true
        default: false
        }
    }

    /// Only as long as what's on it: the status widgets show their icons,
    /// and a label slides out under the pointer.
    var compact: Bool {
        switch self {
        case .pills, .notch, .dock: true
        default: false
        }
    }

    /// Drops below the notch on a display with one.
    var dropsBelowNotch: Bool { self == .float }

    /// The window casts a shadow round what's drawn: the floating shapes.
    var castsShadow: Bool {
        switch self {
        case .float, .split, .pills, .dock: true
        default: false
        }
    }

    /// The bar's own config, cut in this style: where it sits and how big.
    public func shape(_ bar: BarConfig) -> BarConfig {
        var b = bar
        b.style = self
        b.panelShape = self == .plate
        switch self {
        case .strip, .plate, .bare:
            break
        case .float:
            b.marginX = max(b.marginX, 10)
            b.marginY = max(b.marginY, 6)
            b.cornerRadius = max(b.cornerRadius, 14)
        case .split, .pills:
            b.edge = .top
            b.marginX = max(b.marginX, 6)
            b.marginY = max(b.marginY, 4)
            b.cornerRadius = 0
        case .notch:
            b.edge = .top
            b.marginX = 0
            b.marginY = 0
            b.cornerRadius = 0
            // a little below the notch, so it sinks into the wings
            b.height += 4
        case .dock:
            b.edge = .bottom
            b.marginX = max(b.marginX, 10)
            b.marginY = max(b.marginY, 8)
            b.height += 8
            b.cornerRadius = 0
        }
        return b
    }

    /// `[bar] style`, or what the older `shape` key meant.
    static func parse(_ style: String?, shape: String?) -> BarStyle {
        if let style, let known = BarStyle(rawValue: style.lowercased()) { return known }
        return shape?.lowercased() == "panel" ? .plate : .strip
    }
}

// MARK: - putting a style on

public enum BarStyles {
    /// Write `style` into the config's `[bar]` section. The config watcher
    /// does the rest.
    @discardableResult
    public static func save(_ style: BarStyle, to file: URL = KShellPaths.configFile) -> Bool {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        var lines = text.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "[bar]" }) else {
            return false
        }
        var end = lines.count
        for i in (start + 1)..<lines.count where lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("[") {
            end = i
            break
        }
        let value = "\"\(style.rawValue)\""
        if let at = (start + 1..<end).first(where: { key(of: lines[$0]) == "style" }) {
            lines[at] = replacing(value: value, in: lines[at])
        } else {
            let after = (start + 1..<end).first(where: { key(of: lines[$0]) == "shape" }) ?? start
            let pad = String(repeating: " ", count: max(1, 16 - "style".count))
            lines.insert("style\(pad)= \(value)\(String(repeating: " ", count: max(1, 13 - value.count)))"
                + "# strip | plate | float | split | pills | notch | bare | dock (alt-shift-s)", at: after + 1)
        }
        return (try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)) != nil
    }

    private static func key(of line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.hasPrefix("#"), let equals = trimmed.firstIndex(of: "=") else { return nil }
        return trimmed[..<equals].trimmingCharacters(in: .whitespaces)
    }

    /// `key = "old"   # comment` with the value swapped and the rest kept.
    private static func replacing(value: String, in line: String) -> String {
        guard let equals = line.firstIndex(of: "=") else { return line }
        let head = line[...equals]
        let rest = line[line.index(after: equals)...]
        let lead = rest.prefix(while: { $0 == " " || $0 == "\t" })
        let body = rest.dropFirst(lead.count)
        var old = body.prefix(while: { $0 != "#" })
        while old.last == " " || old.last == "\t" { old = old.dropLast() }
        let tail = body.dropFirst(old.count)
        let gap = tail.isEmpty ? "" : String(repeating: " ", count: max(1, old.count + tail.prefix(while: { $0 == " " }).count - value.count))
        return head + lead + value + gap + tail.drop(while: { $0 == " " })
    }

    // MARK: windows keep clear of it

    /// How far the bar reaches into the screen from its edge, on a display
    /// whose notch (if any) is `notch` points tall.
    static func reach(_ bar: BarConfig, notch: CGFloat) -> CGFloat {
        let drop = bar.style.dropsBelowNotch && bar.edge == .top ? notch : 0
        return CGFloat(bar.marginY + bar.height) + drop
    }

    /// AeroSpace's outer gaps for a bar cut this way: windows tile clear of
    /// it, a few points off, on the built-in display (whose notch row macOS
    /// already keeps windows out of) and any other.
    static func gaps(for bar: BarConfig, notch: CGFloat) -> (builtIn: Int, other: Int, bottom: Int) {
        let full = Self.reach(bar, notch: notch)
        let plain = Self.reach(bar, notch: 0)
        guard bar.edge == .top else { return (10, 10, Int(plain.rounded()) + 11) }
        let intoBuiltIn = max(0, full - notch)
        return (max(10, Int(intoBuiltIn.rounded()) + 13), max(10, Int(plain.rounded()) + 11), 10)
    }

    /// The notch's height on the built-in display; a notched Mac's 32 when the
    /// lid is shut and it can't be asked.
    static var builtInNotch: CGFloat {
        let builtIn = NSScreen.screens.first { $0.localizedName.localizedCaseInsensitiveContains("built-in") }
        return builtIn.map { $0.safeAreaInsets.top } ?? 32
    }

    /// The AeroSpace config, followed through its symlink so it stays one.
    static var aerospaceConfig: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [home.appendingPathComponent(".aerospace.toml"),
                          home.appendingPathComponent(".config/aerospace/aerospace.toml")]
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }?.resolvingSymlinksInPath()
    }

    /// Set AeroSpace's top and bottom outer gaps for `bar` and reload it.
    /// Only the two values change; the rest of the file is left as it is.
    @discardableResult
    public static func fitWindows(to bar: BarConfig) -> Bool {
        guard let file = aerospaceConfig, let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        let gaps = gaps(for: bar, notch: builtInNotch)
        var lines = text.components(separatedBy: "\n")
        var changed = false
        for i in lines.indices {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            let value: String
            if trimmed.hasPrefix("outer.top") {
                value = "[{ monitor.\"Built-in\" = \(gaps.builtIn) }, \(gaps.other)]"
            } else if trimmed.hasPrefix("outer.bottom") {
                value = "\(gaps.bottom)"
            } else {
                continue
            }
            guard let equals = lines[i].firstIndex(of: "=") else { continue }
            let rest = lines[i][lines[i].index(after: equals)...]
            let lead = rest.prefix(while: { $0 == " " || $0 == "\t" })
            let comment = rest.firstIndex(of: "#").map { "  " + rest[$0...] } ?? ""
            let line = lines[i][...equals] + lead + value + comment
            if line != lines[i] {
                lines[i] = line
                changed = true
            }
        }
        guard changed else { return true }
        guard (try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)) != nil else {
            return false
        }
        Shell.runDetached("aerospace reload-config")
        return true
    }
}
