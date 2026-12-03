import AppKit
import QuartzCore

/// How an Obsidian panel comes and goes: cracked into being, and cleaved
/// away.
///
/// Opening: the glass is struck near its big corner and cracks race out
/// across it, cold white; the panel is there with them, set firmly in place
/// with no bounce; then the cracks fill with heat, glow ember and fuse shut,
/// and the heat cools into smooth black glass. Closing: the cracks race
/// across it again, chips fly off the big corner, and it falls away in two
/// hard steps.
final class ObsidianPanelMotion: PanelTimeline {
    struct Frame: Equatable {
        /// The cracks drawn so far, 0…1.
        var cracks: CGFloat = 0
        /// How white the cracks are, 0…1.
        var white: CGFloat = 0
        /// How much heat is in them, 0…1.
        var heat: CGFloat = 0
        var presence: CGFloat = 0
        /// Its size about its centre.
        var size: CGFloat = 1
        var flash: CGFloat = 0
        /// Strikes so far, for the cracks' shape.
        var strikes = 0
        var closing = false
    }

    /// Glass is set, not thrown: stiff and barely under-damped.
    static let set = Spring(response: 0.2, damping: 0.9)
    static let race: Double = 0.12
    static let closeDuration: Double = 0.36
    static let slack: (out: CGFloat, side: CGFloat) = (40, 40)
    var slack: (out: CGFloat, side: CGFloat) { Self.slack }

    private(set) var frame = Frame()
    var onStep: (() -> Void)?
    var onSettle: ((Bool) -> Void)?
    private let obsidianLights = ObsidianPanelLights()
    var lights: CALayer { obsidianLights.layer }

    private var clock: FrameClock?
    private var opening = false
    private var t: Double = 0
    private var size = SpringValue(0.985)
    private var closeFrom = Frame()

    init(screen: NSScreen) {
        clock = FrameClock(screen: screen) { [weak self] dt in self?.step(dt) ?? false }
    }

    deinit { clock?.stop() }

    func open() {
        opening = true
        t = 0
        size = SpringValue(0.985)
        size.target = 1
        frame = Frame(size: 0.985, strikes: frame.strikes + 1)
        clock?.start()
    }

    func close() {
        opening = false
        t = 0
        closeFrom = frame
        closeFrom.strikes += 1
        clock?.start()
    }

    func reset() {
        clock?.stop()
        frame = Frame()
        obsidianLights.clear()
    }

    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    private static func ease(_ x: Double) -> Double { let c = clamp(x); return 1 - pow(1 - c, 3) }

    private func step(_ dt: Double) -> Bool {
        t += dt
        var f = frame
        var done = false
        if opening {
            f.closing = false
            f.cracks = CGFloat(Self.ease(t / Self.race))
            f.flash = CGFloat(0.35 * max(0, 1 - t / 0.18))
            f.presence = CGFloat(Self.ease((t - 0.03) / 0.2))
            size.advance(by: dt, spring: Self.set)
            f.size = CGFloat(size.value)
            // white as they race, heat as they fuse, then cooled
            f.white = CGFloat(1 - Self.clamp((t - 0.2) / 0.16))
            let heating = Self.clamp((t - 0.16) / 0.12)
            let cooling = Self.clamp((t - 0.32) / 0.3)
            f.heat = CGFloat(heating * (1 - cooling))
            done = t > 0.62 && size.isSettled
            if done {
                size.settle()
                f = Frame(presence: 1, size: 1, strikes: f.strikes)
            }
        } else {
            f = closeFrom
            f.closing = true
            f.cracks = CGFloat(Self.ease(t / 0.1))
            f.white = CGFloat(1 - Self.clamp((t - 0.2) / 0.14))
            f.heat = 0
            f.flash = CGFloat(0.25 * Self.clamp(t / 0.08) * (1 - Self.clamp((t - 0.1) / 0.12)))
            // cleaved: two hard steps down, then gone
            let after = t - 0.11
            f.presence = after < 0 ? 1 : after < 0.07 ? 0.62 : after < 0.15 ? 0.28 : 0
            f.size = 1 - 0.03 * CGFloat(Self.ease(after / 0.22))
            done = t >= Self.closeDuration
            if done { f = Frame(strikes: f.strikes) }
        }
        frame = f
        onStep?()
        if done { onSettle?(opening) }
        return !done
    }

    func layout(full: NSRect, edge: OverlayEdge, style: PanelStyle) -> PanelTimelineLayout {
        let s = max(0.02, frame.size)
        let rect = NSRect(x: full.midX - full.width * s / 2, y: full.midY - full.height * s / 2,
                          width: full.width * s, height: full.height * s)
        let p = frame.presence
        return PanelTimelineLayout(
            rect: rect,
            style: style,
            squash: true,
            hostAlpha: p,
            glassFade: p,
            chromeAlpha: p,
            bloom: frame.flash,
            bloomColour: Obsidian.glint
        )
    }

    func placeLights(rect: CGRect, edge: OverlayEdge) {
        obsidianLights.place(frame, rect: rect, edge: edge)
    }
}

/// The light of an Obsidian panel's cracking and cleaving: the cracks across
/// it, white then ember, and the chips that fly off it closing.
final class ObsidianPanelLights {
    let layer = CALayer()
    private let cracks = CALayer()
    private let glow: CAShapeLayer
    private let core: CAShapeLayer
    private let heat: CAShapeLayer
    private let chips = CAEmitterLayer()
    private var lastStrikes = -1
    private var lastSize: CGSize = .zero
    private var chipped = false

    init() {
        let layers = Obsidian.crackLayers(in: .zero, glow: 4, core: 0.9)
        glow = layers.glow
        core = layers.core
        heat = layers.heat
        layer.masksToBounds = false
        for shape in [glow, core, heat] { cracks.addSublayer(shape) }
        layer.addSublayer(cracks)

        chips.emitterShape = .point
        chips.renderMode = .unordered
        chips.birthRate = 0
        chips.emitterCells = Obsidian.chips(rate: 260, velocity: 150, lifetime: 0.75, scale: 0.45)
        layer.addSublayer(chips)
    }

    func place(_ frame: ObsidianPanelMotion.Frame, rect: CGRect, edge: OverlayEdge) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        guard frame.cracks > 0.001, frame.white + frame.heat > 0.01 else {
            for shape in [glow, core, heat] { shape.opacity = 0 }
            if !frame.closing { chipped = false }
            return
        }
        // drawn once a strike at the panel's resting size, then scaled with it
        if frame.strikes != lastStrikes {
            lastStrikes = frame.strikes
            lastSize = rect.size
            chipped = false
            let size = CGSize(width: rect.width / max(0.5, frame.size), height: rect.height / max(0.5, frame.size))
            lastSize = size
            let path = Obsidian.panelCracks(size: size, seed: frame.strikes * 19 + 3)
            cracks.bounds = CGRect(origin: .zero, size: size)
            for shape in [glow, core, heat] {
                shape.frame = cracks.bounds
                shape.path = path
            }
        }
        cracks.position = CGPoint(x: rect.midX, y: rect.midY)
        cracks.transform = CATransform3DMakeScale(rect.width / max(1, lastSize.width), rect.height / max(1, lastSize.height), 1)
        for shape in [glow, core, heat] { shape.strokeEnd = frame.cracks }
        glow.opacity = Float(frame.white * 0.9)
        core.opacity = Float(frame.white)
        heat.opacity = Float(frame.heat)

        // chips off the big corner, as it cleaves
        if frame.closing, !chipped, frame.cracks >= 0.95 {
            chipped = true
            chips.frame = layer.bounds
            chips.emitterPosition = CGPoint(x: rect.minX + rect.width * 0.12, y: rect.maxY - rect.height * 0.14)
            Arcane.burst(chips, strength: 1, for: 0.06)
        }
    }

    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shape in [glow, core, heat] { shape.opacity = 0 }
        chips.birthRate = 0
        CATransaction.commit()
        chipped = false
    }
}
