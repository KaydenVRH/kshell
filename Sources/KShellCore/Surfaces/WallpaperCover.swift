import AppKit

/// lwp's shader wallpaper, lifted over a display's windows while a workspace
/// switch slides pictures of them across it.
///
/// A still picture of the desktop under the sliding windows froze a live
/// wallpaper mid-motion — and jumped to wherever it had got to when the real
/// desktop came back. Lifted, the wallpaper hides the real windows itself and
/// keeps moving the whole time. lwp also puts a flat black or white backdrop
/// where it was (see `Matte`), which is how translucent windows are separated
/// from it.
///
/// The protocol is lwp's `/tmp/lwp/cover` (see lwp's `shader.rs`).
final class WallpaperCover {
    enum Backdrop: Int {
        case none = 0, black = 1, white = 2
    }

    private static let clockFile = "/tmp/lwp/clock"
    private static let coverFile = "/tmp/lwp/cover"
    private static let ackFile = "/tmp/lwp/cover-ack"
    /// How long a request holds if nothing takes it back: a shell that dies
    /// mid-switch must not leave the desktop covered.
    private static let lease: TimeInterval = 2

    private let lock = NSLock()
    private var seq = UInt64(Date().timeIntervalSince1970 * 1000)
    /// What lwp last confirmed it has behind the wallpaper.
    private(set) var backdrop: Backdrop = .none
    /// Where the wallpaper was last lifted.
    private var origin: CGPoint = .zero

    /// Whether a wallpaper that answers cover requests is running.
    static var available: Bool {
        guard let text = try? String(contentsOfFile: clockFile, encoding: .utf8) else { return false }
        let parts = text.split(whereSeparator: \.isWhitespace)
        guard parts.count >= 4, parts[3] == "cover", let pid = Int32(parts[2]) else { return false }
        return kill(pid, 0) == 0
    }

    /// Whether the running wallpaper moves enough for a workspace switch to
    /// keep it live behind the slide. A near-still one (lwp draws it at
    /// under 25 frames a second: Dusk, Solitude, Paper, Moss) does better
    /// with the plain switch over a still of the desktop: lifting the
    /// wallpaper costs every translucent window two extra pictures each way,
    /// a quarter of a second nobody would see the wallpaper move in.
    static var lively: Bool {
        guard available, let text = try? String(contentsOfFile: clockFile, encoding: .utf8) else { return false }
        let fps = text.split(whereSeparator: \.isWhitespace)
            .first { $0.hasPrefix("fps=") }
            .flatMap { Double($0.dropFirst(4)) }
        // an lwp that doesn't say draws at 30
        return (fps ?? 30) >= 25
    }

    /// Lift the wallpaper over the display whose AppKit frame starts at
    /// `origin`, with `backdrop` where it was — and wait until it has. Off the
    /// main thread: it waits on lwp.
    @discardableResult
    func cover(_ origin: CGPoint, backdrop: Backdrop) -> Bool {
        send(level: Int(WindowLevel.cover.rawValue), backdrop: backdrop, origin: origin)
    }

    /// Put the wallpaper back on the desktop, and wait until it is.
    ///
    /// A matting backdrop is taken away first, while the wallpaper still
    /// hides it: asked for in one go, the window server could show the
    /// lowered wallpaper a frame before the backdrop was gone — a white flash
    /// in the gaps round a translucent window, and through its glass.
    @discardableResult
    func uncover() -> Bool {
        lock.lock()
        let backdrop = backdrop
        let origin = origin
        lock.unlock()
        if backdrop != .none {
            send(level: Int(WindowLevel.cover.rawValue), backdrop: .none, origin: origin)
        }
        return send(level: 0, backdrop: .none, origin: .zero)
    }

    private func send(level: Int, backdrop: Backdrop, origin: CGPoint) -> Bool {
        let done = request(level: level, backdrop: backdrop, origin: origin)
        lock.lock()
        self.backdrop = done ? backdrop : .none
        if level != 0 { self.origin = origin }
        lock.unlock()
        return done
    }

    private func request(level: Int, backdrop: Backdrop, origin: CGPoint) -> Bool {
        lock.lock()
        seq += 1
        let seq = seq
        lock.unlock()
        let until = Date().timeIntervalSince1970 + Self.lease
        let line = "\(seq) \(level) \(backdrop.rawValue) \(until) \(origin.x) \(origin.y)\n"
        // Written whole and renamed into place: lwp must never read half a line.
        let temporary = Self.coverFile + ".\(getpid())"
        guard (try? line.write(toFile: temporary, atomically: false, encoding: .utf8)) != nil,
              rename(temporary, Self.coverFile) == 0 else { return false }

        let deadline = Date().addingTimeInterval(0.15)
        while Date() < deadline {
            if let ack = try? String(contentsOfFile: Self.ackFile, encoding: .utf8),
               UInt64(ack.trimmingCharacters(in: .whitespacesAndNewlines)) == seq {
                // lwp has changed its windows; give the window server a frame
                // to show it.
                usleep(12_000)
                return true
            }
            usleep(1_000)
        }
        return false
    }
}
