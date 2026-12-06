import Foundation

/// kshell's own "reduce motion": while it's off, everything kshell animates
/// stands still — workspace switches jump, menus simply appear and go, and
/// the themes' switch-ins, glints, flashes and pointer trails stay away —
/// exactly as with macOS's Reduce motion, without touching the rest of the
/// Mac. `Motion.reduced` reads it.
///
/// Flip it with `kshell trigger animations_toggle` (`animations_on`,
/// `animations_off`) or the `animations` bar widget. It survives restarts: a
/// marker file in `~/.local/state/kshell` says it's off.
public final class AnimationSwitch: ObservableObject {
    public static let shared = AnimationSwitch()

    @Published public private(set) var isOn: Bool

    static var stateFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state/kshell/animations-off")
    }

    private init() {
        isOn = !FileManager.default.fileExists(atPath: Self.stateFile.path)
    }

    public func toggle() { set(!isOn) }

    public func set(_ on: Bool) {
        guard on != isOn else { return }
        isOn = on
        let file = Self.stateFile
        if on {
            try? FileManager.default.removeItem(at: file)
        } else {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: file.path, contents: Data())
        }
    }
}
