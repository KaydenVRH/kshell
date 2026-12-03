import AppKit

/// The Arcane wallpaper's sigil, answering the menus.
///
/// lwp's `arcane` shader reads a pull of layer 9 as a summoning: a menu at
/// this place and size, opened at this moment of the shader's clock and closed
/// at that one. The sigil's heart flares and sends a bolt along a ley line to
/// where the menu stands, and a circle of runes writes itself into the sky
/// behind it; when the menu closes the circle unwinds and the light runs home.
/// One summoning at a time — the latest menu's.
enum ArcaneSky {
    /// The shader's code for a summoning in `/tmp/lwp/pull`.
    static let layer = 9

    /// The astrolabe and its colourways: lwp builds each variant from the
    /// `arcane` source, so they all answer a summoning the same way.
    static let shaders: Set<String> = ["arcane", "arcane-bloodmoon", "arcane-verdant", "arcane-moonsteel"]

    static func clock() -> SlateSky.Clock? { SlateSky.clock(named: shaders) }

    static var available: Bool { clock() != nil }

    /// Who summoned last, and what they asked for (in the shader's space).
    private static var owner: ObjectIdentifier?
    private static var request: (centre: CGPoint, half: CGSize, opened: Float, display: CGPoint)?

    /// A menu filling `rect` (screen points) on `screen` has just opened.
    static func summon(_ rect: NSRect, on screen: NSScreen, by summoner: AnyObject) {
        guard let clock = clock(), rect.width > 0, rect.height > 0 else { return }
        let frame = screen.frame
        let aspect = frame.width / max(frame.height, 1)
        // the shader's centred space: y up, the height spanning -1…1
        let centre = CGPoint(x: ((rect.midX - frame.minX) / frame.width - 0.5) * aspect * 2,
                             y: ((rect.midY - frame.minY) / frame.height - 0.5) * 2)
        let half = CGSize(width: rect.width / frame.height, height: rect.height / frame.height)
        let opened = SlateSky.time(clock)
        owner = ObjectIdentifier(summoner)
        // each display has its own sky: only the menu's answers
        request = (centre, half, opened, frame.origin)
        write(centre: centre, half: half, opened: opened, closed: 1e9, display: frame.origin)
    }

    /// The menu `summoner` summoned is closing: let the circle go.
    static func release(by summoner: AnyObject) {
        guard owner == ObjectIdentifier(summoner), let request, let clock = clock() else { return }
        owner = nil
        self.request = nil
        write(centre: request.centre, half: request.half, opened: request.opened, closed: SlateSky.time(clock),
              display: request.display)
    }

    private static func write(centre: CGPoint, half: CGSize, opened: Float, closed: Float, display: CGPoint) {
        func n(_ v: CGFloat) -> String { String(format: "%.4f", Double(v)) }
        let line = "\(layer) \(n(centre.x)) \(n(centre.y)) \(opened) \(closed) \(n(half.width)) \(n(half.height))"
            + " \(n(display.x)) \(n(display.y))\n"
        try? line.write(toFile: SlateSky.pullFile, atomically: true, encoding: .utf8)
    }
}
