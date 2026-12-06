import Foundation
import QuartzCore

/// kshell's own "reduce motion": while it's off, everything kshell animates
/// stands still — workspace switches jump, menus simply appear and go, and
/// the themes' switch-ins, glints, flashes and pointer trails stay away —
/// exactly as with macOS's Reduce motion, without touching the rest of the
/// Mac. `Motion.reduced` reads it.
///
/// Flip it with `kshell trigger animations_toggle` (`animations_on`,
/// `animations_off`) or the `animations` bar widget. It lives in a marker
/// file in `~/.local/state/kshell`, so it survives restarts and other apps
/// built on kshell's panels (kbrowse) follow it too: they look at the file
/// again at most twice a second.
public final class AnimationSwitch: ObservableObject {
    public static let shared = AnimationSwitch()

    @Published public private(set) var isOn: Bool

    static var stateFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state/kshell/animations-off")
    }

    private var checked: CFTimeInterval = 0

    private init() {
        isOn = !FileManager.default.fileExists(atPath: Self.stateFile.path)
        checked = CACurrentMediaTime()
    }

    /// Whether animations are on now, as the file says — flipped by this
    /// process or another one. Cheap enough to ask every frame.
    var current: Bool {
        let now = CACurrentMediaTime()
        if now - checked > 0.5 {
            checked = now
            let on = !FileManager.default.fileExists(atPath: Self.stateFile.path)
            if on != isOn { isOn = on }
        }
        return isOn
    }

    public func toggle() { set(!current) }

    public func set(_ on: Bool) {
        checked = CACurrentMediaTime()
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
