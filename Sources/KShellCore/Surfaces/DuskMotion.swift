import AppKit
import QuartzCore

/// How a Dusk panel comes and goes: born out of a star, and collapsing back
/// into one.
///
/// Opening: a point of light ignites in the middle of where the panel will
/// be — a hot white heart, a lens flare across it — and bursts, throwing
/// stardust out in every direction. The panel opens out of it as a widening
/// portal, a disc of sky growing until it reaches every corner, a shockwave
/// of lavender and starlight warming to the afterglow riding its edge, and
/// the star fades into the panel's light. About a third of a second to use.
/// Closing: the portal collapses back into the middle, the shockwave riding
/// its edge inward, and where it vanishes the star flares once — throwing a
/// last puff of stardust — and goes out.
final class DuskPanelMotion: PanelTimeline {
    struct Frame: Equatable {
        /// How far the portal has opened, 0…1 (1 past every corner).
        var iris: CGFloat = 0
        /// The star at its heart, 0…1.
        var star: CGFloat = 0
        /// The shockwave riding the portal's edge, 0…1.
        var wave: CGFloat = 0
        /// The content's alpha.
        var presence: CGFloat = 0
        /// A wash of starlight over the content.
        var bloom: CGFloat = 0
        /// Bumped each time stardust should burst.
        var bursts = 0
        var closing = false
    }

    static let openDuration: Double = 0.62
    static let closeDuration: Double = 0.5
    /// Room for the flare and the stardust.
    static let slack: (out: CGFloat, side: CGFloat) = (28, 28)
    var slack: (out: CGFloat, side: CGFloat) { Self.slack }

    private(set) var frame = Frame()
    var onStep: (() -> Void)?
    var onSettle: ((Bool) -> Void)?
    private let duskLights = DuskPanelLights()
    var lights: CALayer { duskLights.layer }

    private var clock: FrameClock?
    private var opening = false
    private var t: Double = 0
    private var closeFrom = Frame()
    private var resting = PanelStyle()
    /// Stardust bursts so far (it only counts up, so the lights never miss one).
    private var burstCount = 0
    private var burstDue = false

    init(screen: NSScreen) {
        clock = FrameClock(screen: screen) { [weak self] dt in self?.step(dt) ?? false }
    }

    deinit { clock?.stop() }

    func open() {
        opening = true
        t = 0
        frame = Frame(bursts: burstCount)
        burstDue = true
        clock?.start()
    }

    func close() {
        opening = false
        t = 0
        closeFrom = frame
        burstDue = true
        clock?.start()
    }

    func reset() {
        clock?.stop()
        frame = Frame(bursts: burstCount)
        burstDue = false
        duskLights.clear()
    }

    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    private static func easeOut(_ x: Double) -> Double { 1 - pow(1 - clamp(x), 3) }
    private static func easeOutQuint(_ x: Double) -> Double { 1 - pow(1 - clamp(x), 5) }
    private static func easeIn(_ x: Double) -> Double { pow(clamp(x), 3) }
    /// Up and back down: 0 → 1 at `peak` → 0 at 1.
    private static func hump(_ x: Double, peak: Double) -> Double {
        let c = clamp(x)
        return c < peak ? easeOut(c / peak) : 1 - easeIn((c - peak) / (1 - peak))
    }

    private func step(_ dt: Double) -> Bool {
        t += dt
        var f = frame
        var done = false
        if opening {
            f.closing = false
            // the star ignites, flares through the burst, and fades into the panel
            f.star = CGFloat(Self.hump((t - 0.0) / 0.42, peak: 0.22))
            if burstDue, t >= 0.05 {
                burstDue = false
                burstCount += 1
            }
            f.bursts = burstCount
            // the portal opens out of it
            f.iris = CGFloat(Self.easeOutQuint((t - 0.05) / 0.36))
            f.wave = CGFloat(Self.clamp((t - 0.05) / 0.05) * (1 - Self.easeIn((t - 0.22) / 0.3)))
            f.presence = CGFloat(Self.easeOut((t - 0.1) / 0.2))
            f.bloom = CGFloat(Self.hump((t - 0.04) / 0.4, peak: 0.25) * 0.22)
            done = t >= Self.openDuration
            if done { f = Frame(iris: 1, presence: 1, bursts: f.bursts) }
        } else {
            f.closing = true
            // the portal collapses into the middle
            let fall = Self.easeIn(t / 0.24)
            f.iris = closeFrom.iris * CGFloat(1 - fall)
            f.wave = CGFloat(Self.clamp(t / 0.05) * (1 - Self.clamp((t - 0.22) / 0.05)))
            f.presence = closeFrom.presence * CGFloat(1 - Self.clamp(t / 0.14))
            f.bloom = CGFloat(Self.clamp(t / 0.2) * 0.18 * (1 - Self.clamp((t - 0.22) / 0.06)))
            // and the star flares where it vanishes
            f.star = CGFloat(Self.hump((t - 0.14) / 0.34, peak: 0.3))
            if burstDue, t >= 0.24 {
                burstDue = false
                burstCount += 1
            }
            f.bursts = burstCount
            done = t >= Self.closeDuration
            if done { f = Frame(bursts: f.bursts) }
        }
        frame = f
        onStep?()
        if done { onSettle?(opening) }
        return !done
    }

    func layout(full: NSRect, edge: OverlayEdge, style: PanelStyle) -> PanelTimelineLayout {
        resting = style
        var shape = style
        shape.iris = max(0.0005, frame.iris)
        return PanelTimelineLayout(
            rect: full,
            style: shape,
            squash: false,
            hostAlpha: frame.presence,
            glassFade: frame.iris > 0.001 ? 1 : 0,
            chromeAlpha: frame.closing ? frame.presence : min(1, frame.iris * 3),
            bloom: frame.bloom * 0.7,
            bloomColour: Dusk.accent
        )
    }

    func placeLights(rect: CGRect, edge: OverlayEdge) {
        duskLights.place(frame, rect: rect, style: resting)
    }
}

/// The light of a Dusk panel's birth and collapse: the star at its heart
/// (a hot core, a soft halo, a lens flare across it), the shockwave riding
/// the portal's edge, and the stardust it throws.
final class DuskPanelLights {
    let layer = CALayer()
    private let halo = CAGradientLayer()
    private let core = CALayer()
    private let flareH = CAGradientLayer()
    private let flareV = CAGradientLayer()
    /// The shockwave: a bright thin ring in layers of glow, kept to the
    /// panel: a wide warm haze, a lavender glow, a core of starlight.
    private let wave = CALayer()
    private let waveRings: [CAShapeLayer] = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]
    private let waveMask = CAShapeLayer()
    private let waveHolder = CALayer()
    private let burst = CAEmitterLayer()
    private var lastBursts = 0

    init() {
        layer.masksToBounds = false

        waveHolder.mask = waveMask
        waveMask.fillColor = NSColor.black.cgColor
        for (ring, (colour, width)) in zip(waveRings, [(Dusk.glow.withAlphaComponent(0.16), CGFloat(22)),
                                                        (Dusk.accent.withAlphaComponent(0.4), CGFloat(8)),
                                                        (Dusk.moon.withAlphaComponent(0.95), CGFloat(1.6))]) {
            ring.fillColor = nil
            ring.strokeColor = colour.cgColor
            ring.lineWidth = width
            wave.addSublayer(ring)
        }
        wave.opacity = 0
        waveHolder.addSublayer(wave)
        layer.addSublayer(waveHolder)

        burst.emitterShape = .point
        burst.renderMode = .additive
        burst.birthRate = 0
        burst.emitterCells = Dusk.burstCells(rate: 420, velocity: 230, lifetime: 0.75, scale: 0.36)
        layer.addSublayer(burst)

        halo.type = .radial
        halo.colors = [Dusk.moon.cgColor, Dusk.accent.withAlphaComponent(0.6).cgColor,
                       Dusk.rose.withAlphaComponent(0.2).cgColor, Dusk.accent.withAlphaComponent(0).cgColor]
        halo.locations = [0, 0.18, 0.5, 1]
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        halo.bounds = CGRect(x: 0, y: 0, width: 120, height: 120)
        halo.opacity = 0
        layer.addSublayer(halo)

        for (streak, long) in [(flareH, CGSize(width: 260, height: 1.6)), (flareV, CGSize(width: 1.2, height: 90))] {
            let horizontal = long.width > long.height
            streak.colors = [Dusk.glow.withAlphaComponent(0).cgColor, Dusk.glow.withAlphaComponent(0.55).cgColor,
                             Dusk.moon.cgColor, Dusk.accent.withAlphaComponent(0.55).cgColor,
                             Dusk.accent.withAlphaComponent(0).cgColor]
            streak.locations = [0, 0.38, 0.5, 0.62, 1]
            streak.startPoint = horizontal ? CGPoint(x: 0, y: 0.5) : CGPoint(x: 0.5, y: 0)
            streak.endPoint = horizontal ? CGPoint(x: 1, y: 0.5) : CGPoint(x: 0.5, y: 1)
            streak.bounds = CGRect(origin: .zero, size: long)
            streak.opacity = 0
            layer.addSublayer(streak)
        }

        core.bounds = CGRect(x: 0, y: 0, width: 26, height: 26)
        let tint = CALayer()
        tint.frame = core.bounds
        tint.backgroundColor = Dusk.moon.cgColor
        let mask = CALayer()
        mask.frame = core.bounds
        mask.contents = Arcane.twinkle
        tint.mask = mask
        core.addSublayer(tint)
        core.opacity = 0
        layer.addSublayer(core)
    }

    func place(_ frame: DuskPanelMotion.Frame, rect: CGRect, style: PanelStyle) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let centre = CGPoint(x: rect.midX, y: rect.midY)

        // the star
        let s = frame.star
        halo.position = centre
        halo.opacity = Float(s)
        halo.transform = CATransform3DMakeScale(0.3 + 1.2 * s, 0.3 + 1.2 * s, 1)
        core.position = centre
        core.opacity = Float(min(1, s * 1.4))
        core.transform = CATransform3DMakeScale(0.4 + 1.1 * s, 0.4 + 1.1 * s, 1)
        flareH.position = centre
        flareH.opacity = Float(s * 0.9)
        flareH.transform = CATransform3DMakeScale(max(0.01, s), 1, 1)
        flareV.position = centre
        flareV.opacity = Float(s * 0.7)
        flareV.transform = CATransform3DMakeScale(1, max(0.01, s), 1)

        // the shockwave, a thin ring at the portal's edge, kept to the panel
        let radius = PanelGeometry.irisRadius(in: rect, iris: frame.iris)
        if frame.wave > 0.01, radius > 2 {
            waveHolder.frame = rect
            waveMask.frame = CGRect(origin: .zero, size: rect.size)
            var whole = style
            whole.iris = 1
            waveMask.path = PanelGeometry.path(in: CGRect(origin: .zero, size: rect.size), style: whole)
            wave.frame = CGRect(origin: .zero, size: rect.size)
            // the glows sit just inside the edge, so the light falls inward
            for (index, ring) in waveRings.enumerated() {
                let r = max(1, radius - [7, 3, 0.8][index])
                ring.frame = wave.bounds
                ring.path = CGPath(ellipseIn: CGRect(x: rect.width / 2 - r, y: rect.height / 2 - r, width: r * 2,
                                                     height: r * 2), transform: nil)
            }
            wave.opacity = Float(frame.wave)
        } else {
            wave.opacity = 0
        }

        burst.emitterPosition = centre
        // a moment of birth rate; not restarting the emitter, which would
        // clear what it has already thrown
        if frame.bursts > lastBursts {
            burst.birthRate = frame.closing ? 0.45 : 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [burst] in burst.birthRate = 0 }
        }
        lastBursts = frame.bursts
    }

    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for sub in [halo, core, flareH, flareV, wave] as [CALayer] { sub.opacity = 0 }
        burst.birthRate = 0
        CATransaction.commit()
    }
}
