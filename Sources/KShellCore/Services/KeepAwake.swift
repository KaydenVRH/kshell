import Foundation

/// Keeps the Mac awake — screen on and unlocked — on request, through
/// `caffeinate`.
///
/// Two things made it unreliable. It asked only for the display and the system
/// to stay up (`-di`), but the screensaver runs on its own idle timer, so the
/// Mac still locked: it takes `-u`, "the user is active", to hold that off. And
/// `caffeinate -w` (which ends it with the shell, so nothing is left keeping the
/// Mac up behind it) ended it at every restart, silently: the widget came back
/// off. Now it's remembered, and a restarted shell turns it back on.
public final class KeepAwake: ObservableObject {
    public static let shared = KeepAwake()

    @Published public private(set) var isOn = false
    private var process: Process?

    /// `-u` holds only for `-t` seconds, so caffeinate runs this long at a
    /// time and is started again while keep-awake is still on.
    static let stint = 3600

    /// Where "on" is remembered across restarts.
    static var stateFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state/kshell/keep-awake")
    }

    public func toggle() { isOn ? stop() : start() }

    /// Turn it back on if it was on when the shell last went down.
    public func restore() {
        if FileManager.default.fileExists(atPath: Self.stateFile.path) { start() }
    }

    public func start() {
        isOn = true
        remember(true)
        launch()
    }

    public func stop() {
        isOn = false
        remember(false)
        let process = process
        self.process = nil
        process?.terminate()
    }

    private func launch() {
        guard process == nil else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        // -d display, -i idle sleep, -m disk, -s sleep on AC power, -u the user
        // is active (no screensaver, no lock); -w ends it with the shell.
        task.arguments = ["-dimsu", "-t", String(Self.stint), "-w", String(ProcessInfo.processInfo.processIdentifier)]
        task.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async {
                guard let self, self.process === ended else { return }
                self.process = nil
                // The hour ran out (or caffeinate was killed): carry on if
                // it's still wanted.
                if self.isOn { self.launch() }
            }
        }
        do {
            try task.run()
            process = task
        } catch {
            isOn = false
            remember(false)
        }
    }

    private func remember(_ on: Bool) {
        let file = Self.stateFile
        if on {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: file.path, contents: Data())
        } else {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
