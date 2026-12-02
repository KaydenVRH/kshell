import AppKit
import QuartzCore

/// How a Phosphor panel comes and goes: printed onto the tube a raster line at
/// a time through a bad signal, and cleared.
///
/// Opening: the panel draws out from the edge it hangs from in hard steps, one
/// raster line at a time, a bright scan head on the newest line split into its
/// colours. The signal is poor: the printing stalls and slips back, the
/// picture tears sideways, drops out for a frame, and bands of corrupt lines
/// (lit, or dead black) flash across it. When the last line is down the tube
/// degausses — a sideways shudder that dies away, with an aftershock or two —
/// and the picture settles. Closing: the signal goes first, a burst of tearing
/// and dropouts, then the panel clears back to the edge in ragged chunks and
/// leaves a cursor that blinks twice where it was and goes out.
///
/// The glitches change on a fixed beat (`slot`), not every display frame, so
/// they read as hard digital steps rather than shimmer.
final class PhosphorPanelMotion: PanelTimeline {
    struct Frame: Equatable {
        /// 0…1 out from the edge, in whole raster lines.
        var depth: CGFloat = 0
        /// The newest line's sideways error, in points.
        var jitter: CGFloat = 0
        /// The degauss shudder, in points.
        var shudder: CGFloat = 0
        /// The scan head's brightness, 0…1.
        var head: CGFloat = 0
        /// The cursor left behind, 0…1 lit.
        var cursor: CGFloat = 0
        var bloom: CGFloat = 0
        /// The picture torn sideways, in points: a hard jump, one beat long.
        var tear: CGFloat = 0
        /// The picture dropping out, 0…1.
        var dropout: CGFloat = 0
        /// How corrupt the signal is, 0…1: the bands of bad lines and the
        /// scan head's colour split.
        var glitch: CGFloat = 0
        /// Which bad lines this beat shows.
        var seed = 0
        var closing = false
    }

    static let printDuration: Double = 0.4
    /// Closing: the signal breaking up, then the clear.
    static let lossDuration: Double = 0.13
    static let clearDuration: Double = 0.22
    static let closeDuration: Double = 0.78
    /// How long one glitch lasts.
    static let beat: Double = 0.042
    static let slack: (out: CGFloat, side: CGFloat) = (12, 30)
    var slack: (out: CGFloat, side: CGFloat) { Self.slack }

    private(set) var frame = Frame()
    var onStep: (() -> Void)?
    var onSettle: ((Bool) -> Void)?
    private let phosphorLights = PhosphorPanelLights()
    var lights: CALayer { phosphorLights.layer }

    private var clock: FrameClock?
    private var opening = false
    private var t: Double = 0
    private var closeFrom = Frame()
    /// Raster lines in the panel, known once it has been laid out.
    private var lines = 30

    init(screen: NSScreen) {
        clock = FrameClock(screen: screen) { [weak self] dt in self?.step(dt) ?? false }
    }

    deinit { clock?.stop() }

    func open() {
        opening = true
        t = Double(frame.depth) * Self.printDuration
        frame = Frame(depth: frame.depth)
        clock?.start()
    }

    func close() {
        opening = false
        t = 0
        closeFrom = frame
        clock?.start()
    }

    func reset() {
        clock?.stop()
        frame = Frame()
        phosphorLights.clear()
    }

    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }

    /// A repeatable 0…1 for beat `n`, draw `k`.
    static func noise(_ n: Int, _ k: Int) -> Double {
        var x = UInt64(bitPattern: Int64(n &* 7919 &+ k &* 104_729 &+ 1))
        x ^= x >> 33
        x = x &* 0xff51_afd7_ed55_8ccd
        x ^= x >> 33
        x = x &* 0xc4ce_b9fe_1a85_ec53
        x ^= x >> 33
        return Double(x % 10_000) / 10_000
    }

    /// A tear this beat, `chance` of one, up to `reach` points either way.
    private static func tear(_ slot: Int, chance: Double, reach: Double) -> CGFloat {
        guard noise(slot, 3) < chance else { return 0 }
        let size = 0.35 + 0.65 * noise(slot, 4)
        return CGFloat((noise(slot, 5) < 0.5 ? -1 : 1) * reach * size)
    }

    /// `fraction` of the panel, snapped down to whole raster lines (never
    /// less than one).
    private func whole(_ fraction: Double) -> CGFloat {
        let n = max(1, Double(lines))
        return CGFloat(min(n, max(1, floor(fraction * n + 0.0001))) / n)
    }

    private func step(_ dt: Double) -> Bool {
        t += dt
        let slot = Int(t / Self.beat)
        var f = frame
        var done = false
        f.seed = slot
        if opening {
            f.closing = false
            f.cursor = 0
            let p = Self.clamp(t / Self.printDuration)
            // the printing stalls and slips back a few lines now and then
            let slip = p < 1 && Self.noise(slot, 1) < 0.3 ? 0.05 + 0.1 * Self.noise(slot, 2) : 0
            f.depth = whole(max(0.02, p - slip))
            // each new line lands a little off true, less as it goes
            let line = Int(Double(f.depth) * Double(lines))
            f.jitter = p < 1 ? CGFloat(((line * 7919) % 5) - 2) * CGFloat(1 - p) : 0
            f.head = p < 1 ? 1 : CGFloat(max(0, 1 - (t - Self.printDuration) / 0.12))
            let since = t - Self.printDuration
            if since > 0 {
                f.shudder = CGFloat(6 * sin(since * 75) * exp(-since * 14))
                f.bloom = CGFloat(0.35 * exp(-since * 9))
                // an aftershock or two as it settles
                let shock = (0.12..<0.16).contains(since) || (0.23..<0.26).contains(since)
                f.glitch = shock ? 0.55 : 0
                f.tear = shock ? Self.tear(slot, chance: 1, reach: 7) : 0
                f.dropout = 0
            } else {
                f.bloom = 0.12
                f.glitch = CGFloat(0.95 - 0.45 * p)
                f.tear = Self.tear(slot, chance: 0.35, reach: 18 * (1 - 0.5 * p))
                f.dropout = Self.noise(slot, 6) < 0.18 ? 0.75 : 0
            }
            done = since > 0.32
            if done { f = Frame(depth: 1) }
        } else {
            f = closeFrom
            f.closing = true
            f.jitter = 0
            f.shudder = 0
            f.seed = slot
            let clearing = t - Self.lossDuration
            if clearing < 0 {
                // the signal goes: tearing, dropouts, bad lines everywhere
                f.glitch = 1
                f.tear = Self.tear(slot, chance: 0.65, reach: 22)
                f.dropout = Self.noise(slot, 6) < 0.4 ? 0.8 : 0
                f.bloom = 0.22
                f.head = 0
            } else {
                // then it clears back to the edge in ragged chunks
                let p = Self.clamp(clearing / Self.clearDuration)
                let hold = Self.noise(slot, 1) < 0.35 ? 0.12 * Self.noise(slot, 2) : 0
                f.depth = p < 1 ? whole(Double(closeFrom.depth) * (1 - max(0, p - hold))) : 0
                f.head = p < 1 ? 0.8 : 0
                f.glitch = p < 1 ? 0.75 : 0
                f.tear = p < 1 ? Self.tear(slot, chance: 0.4, reach: 14) : 0
                f.dropout = p < 1 && Self.noise(slot, 6) < 0.2 ? 0.6 : 0
                f.bloom = 0
            }
            // the cursor: on, off, on, off, then out
            let since = clearing - Self.clearDuration
            if since > 0 {
                let blink = Int(since / 0.1)
                f.cursor = blink % 2 == 0 && blink < 4 ? CGFloat(1 - since / 0.5) : 0
            }
            done = t >= Self.closeDuration
            if done { f = Frame() }
        }
        frame = f
        onStep?()
        if done { onSettle?(opening) }
        return !done
    }

    func layout(full: NSRect, edge: OverlayEdge, style: PanelStyle) -> PanelTimelineLayout {
        let alongX = edge == .top || edge == .bottom
        let fullDepth = alongX ? full.height : full.width
        lines = max(4, Int(fullDepth / Phosphor.line))
        let depth = max(0, fullDepth * frame.depth)
        var rect: NSRect
        switch edge {
        case .bottom: rect = NSRect(x: full.minX, y: full.minY, width: full.width, height: depth)
        case .top: rect = NSRect(x: full.minX, y: full.maxY - depth, width: full.width, height: depth)
        case .leading: rect = NSRect(x: full.minX, y: full.minY, width: depth, height: full.height)
        case .trailing: rect = NSRect(x: full.maxX - depth, y: full.minY, width: depth, height: full.height)
        }
        // a tear always throws the picture sideways across the screen, the way
        // a losing horizontal hold does, whichever edge the panel hangs from
        let sideways = frame.jitter + frame.shudder
        if alongX { rect.origin.x += sideways } else { rect.origin.y += sideways }
        rect.origin.x += frame.tear
        let shown = frame.closing ? 1 : (frame.depth > 0.05 ? 1 : 0) as CGFloat
        return PanelTimelineLayout(
            rect: rect,
            style: style,
            squash: false,
            hostAlpha: shown * (1 - frame.dropout),
            glassFade: 1,
            chromeAlpha: 1 - frame.dropout * 0.6,
            bloom: frame.bloom,
            bloomColour: Phosphor.green
        )
    }

    func placeLights(rect: CGRect, edge: OverlayEdge) {
        phosphorLights.place(frame, rect: rect, edge: edge)
    }
}

/// The light of a Phosphor panel's printing and clearing: the scan head on
/// the newest raster line with its colours split off either side, the bands
/// of corrupt lines a bad signal throws across the picture, and the cursor
/// left behind. Colours are set as it's placed, so they follow the theme.
final class PhosphorPanelLights {
    let layer = CALayer()
    private let head = CAGradientLayer()
    /// The scan head's colour split: amber one way, pale the other.
    private let ghosts = [CALayer(), CALayer()]
    /// Bands of bad lines, lit or dead.
    private let bands = (0..<7).map { _ in CALayer() }
    private let cursor = CALayer()

    init() {
        layer.masksToBounds = false
        for ghost in ghosts {
            ghost.opacity = 0
            layer.addSublayer(ghost)
        }
        head.locations = [0, 0.1, 0.5, 0.9, 1]
        head.shadowRadius = 7
        head.shadowOpacity = 1
        head.shadowOffset = .zero
        head.opacity = 0
        layer.addSublayer(head)
        for band in bands {
            band.opacity = 0
            layer.addSublayer(band)
        }
        cursor.shadowRadius = 6
        cursor.shadowOpacity = 1
        cursor.shadowOffset = .zero
        cursor.opacity = 0
        layer.addSublayer(cursor)
    }

    func place(_ frame: PhosphorPanelMotion.Frame, rect: CGRect, edge: OverlayEdge) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let green = Phosphor.green.cgColor
        head.colors = [Phosphor.green.withAlphaComponent(0).cgColor, Phosphor.pale.cgColor, NSColor.white.cgColor,
                       Phosphor.pale.cgColor, Phosphor.green.withAlphaComponent(0).cgColor]
        head.shadowColor = green
        cursor.backgroundColor = green
        cursor.shadowColor = green

        head.opacity = Float(frame.head)
        let split = frame.head > 0 ? frame.glitch : 0
        if frame.head > 0, rect.width > 0, rect.height > 0 {
            let thickness: CGFloat = 2
            let vertical = edge == .leading || edge == .trailing
            switch edge {
            case .bottom: head.frame = CGRect(x: rect.minX - 6, y: rect.maxY - thickness, width: rect.width + 12, height: thickness)
            case .top: head.frame = CGRect(x: rect.minX - 6, y: rect.minY, width: rect.width + 12, height: thickness)
            case .leading: head.frame = CGRect(x: rect.maxX - thickness, y: rect.minY - 6, width: thickness, height: rect.height + 12)
            case .trailing: head.frame = CGRect(x: rect.minX, y: rect.minY - 6, width: thickness, height: rect.height + 12)
            }
            head.startPoint = vertical ? CGPoint(x: 0.5, y: 0) : CGPoint(x: 0, y: 0.5)
            head.endPoint = vertical ? CGPoint(x: 0.5, y: 1) : CGPoint(x: 1, y: 0.5)
            head.shadowPath = CGPath(rect: head.bounds, transform: nil)
            // the split shifts each beat, wider the worse the signal
            let shift = 3 + 4 * CGFloat(PhosphorPanelMotion.noise(frame.seed, 7)) * frame.glitch
            for (n, ghost) in ghosts.enumerated() {
                let way: CGFloat = n == 0 ? -1 : 1
                ghost.backgroundColor = (n == 0 ? Phosphor.amber : Phosphor.pale).cgColor
                ghost.frame = vertical
                    ? head.frame.offsetBy(dx: way * shift * 0.4, dy: way * shift).insetBy(dx: -0.5, dy: 0)
                    : head.frame.offsetBy(dx: way * shift, dy: way * shift * 0.4).insetBy(dx: 0, dy: -0.5)
            }
        }
        for ghost in ghosts { ghost.opacity = Float(0.7 * split) }

        // bad lines: a few bands a beat, across the picture, lit or dead
        let showing = rect.width > 0 && rect.height > 0 ? Int((frame.glitch * CGFloat(bands.count)).rounded(.up)) : 0
        for (n, band) in bands.enumerated() {
            func draw(_ k: Int) -> CGFloat { CGFloat(PhosphorPanelMotion.noise(frame.seed * 13 + n, k)) }
            guard n < showing, draw(0) < 0.75 else {
                band.opacity = 0
                continue
            }
            let height = 1 + 17 * draw(1) * draw(1)
            let width = rect.width * (0.3 + 0.7 * draw(2))
            let x = rect.minX + (rect.width - width) * draw(3) + (draw(4) - 0.5) * 40
            let y = rect.minY + (rect.height - height) * draw(5)
            band.frame = CGRect(x: x, y: y, width: width, height: height)
            let dead = draw(6) < 0.4
            let lit = [Phosphor.green, Phosphor.pale, Phosphor.amber][Int(draw(7) * 3) % 3]
            band.backgroundColor = (dead ? Phosphor.tube : lit).cgColor
            band.opacity = Float((dead ? 0.95 : 0.55) * frame.glitch)
        }

        cursor.opacity = Float(frame.cursor)
        if frame.cursor > 0 {
            // at the leading end of the edge it cleared back to
            let size = CGSize(width: 9, height: 15)
            switch edge {
            case .bottom: cursor.frame = CGRect(x: rect.minX + 18, y: rect.minY + 3, width: size.width, height: size.height)
            case .top: cursor.frame = CGRect(x: rect.minX + 18, y: rect.maxY - size.height - 3, width: size.width, height: size.height)
            case .leading: cursor.frame = CGRect(x: rect.minX + 3, y: rect.maxY - 30, width: size.width, height: size.height)
            case .trailing: cursor.frame = CGRect(x: rect.maxX - size.width - 3, y: rect.maxY - 30, width: size.width, height: size.height)
            }
        }
    }

    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        head.opacity = 0
        cursor.opacity = 0
        for ghost in ghosts { ghost.opacity = 0 }
        for band in bands { band.opacity = 0 }
        CATransaction.commit()
    }
}
