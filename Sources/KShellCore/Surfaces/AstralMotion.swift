import AppKit
import QuartzCore

/// How an Astral panel comes and goes: as a star.
///
/// Opening: a point of light catches where the panel will be and throws out
/// four thin points; the star swells — hollow-sided at first, a sparkle the
/// panel's own shape, then fuller — with the panel inside it. As its points
/// touch the edges, light runs along them both ways to the corners, and a star
/// catches on each tip. About a third of a second to use.
/// Closing: the light runs home from the tips, the panel thins back to a
/// sparkle, and the point of light winks out.
final class AstralPanelMotion: PanelTimeline {
    struct Frame: Equatable {
        /// How much of the panel's star there is, 0…1.
        var sparkle: CGFloat = 0
        /// The point of light at its heart, 0…1.
        var star: CGFloat = 0
        /// The light on the swelling star's edge, 0…1.
        var rim: CGFloat = 0
        /// The light along the edges: where, 0 (the middles) … 1 (the
        /// corners), and how bright.
        var run: CGFloat = 0
        var runLight: CGFloat = 0
        /// The stars on the tips, 0…1.
        var tips: CGFloat = 0
        /// The content's alpha.
        var presence: CGFloat = 0
        /// A wash of starlight over the content.
        var bloom: CGFloat = 0
        /// Bumped each time stardust should burst.
        var bursts = 0
        var closing = false
    }

    static let openDuration: Double = 0.78
    static let closeDuration: Double = 0.46
    /// Room for the tips' stars and the stardust.
    static let slack: (out: CGFloat, side: CGFloat) = (30, 30)
    var slack: (out: CGFloat, side: CGFloat) { Self.slack }

    private(set) var frame = Frame()
    var onStep: (() -> Void)?
    var onSettle: ((Bool) -> Void)?
    private let astralLights = AstralPanelLights()
    var lights: CALayer { astralLights.layer }

    private var clock: FrameClock?
    private var opening = false
    private var t: Double = 0
    private var closeFrom = Frame()
    private var resting = PanelStyle()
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
        astralLights.clear()
    }

    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    private static func easeOut(_ x: Double) -> Double { 1 - pow(1 - clamp(x), 3) }
    private static func easeIn(_ x: Double) -> Double { pow(clamp(x), 3) }
    private static func smooth(_ x: Double) -> Double {
        let c = clamp(x)
        return c * c * (3 - 2 * c)
    }
    private static func hump(_ x: Double, peak: Double) -> Double {
        let c = clamp(x)
        return c < peak ? easeOut(c / peak) : 1 - smooth((c - peak) / (1 - peak))
    }

    /// The timeline, opening, `t` seconds in.
    static func opened(at t: Double) -> Frame {
        guard t < openDuration else { return Frame(sparkle: 1, presence: 1) }
        var f = Frame()
        f.star = CGFloat(hump(t / 0.4, peak: 0.2))
        // out to a thin sparkle at once, a breath, then swelling
        f.sparkle = CGFloat(0.42 * easeOut(t / 0.1) + 0.58 * smooth((t - 0.07) / 0.22))
        f.rim = CGFloat(clamp(t / 0.04) * (1 - smooth((t - 0.2) / 0.14)))
        f.run = CGFloat(easeOut((t - 0.17) / 0.32))
        f.runLight = CGFloat(clamp((t - 0.17) / 0.04) * (1 - smooth((t - 0.36) / 0.24)))
        f.tips = CGFloat(hump((t - 0.3) / 0.48, peak: 0.25))
        f.presence = CGFloat(easeOut((t - 0.11) / 0.2))
        f.bloom = CGFloat(hump((t - 0.03) / 0.4, peak: 0.3) * 0.2)
        return f
    }

    /// The timeline, closing from `from`, `t` seconds in.
    static func closed(from: Frame, at t: Double) -> Frame {
        guard t < closeDuration else { return Frame(closing: true) }
        var f = Frame(closing: true)
        f.tips = CGFloat(hump(t / 0.16, peak: 0.25) * 0.8)
        f.run = CGFloat(1 - smooth(t / 0.16))
        f.runLight = CGFloat(clamp(t / 0.03) * (1 - clamp((t - 0.12) / 0.05)))
        f.sparkle = from.sparkle * CGFloat(1 - easeIn((t - 0.02) / 0.26))
        f.rim = CGFloat(clamp((t - 0.04) / 0.06) * (1 - clamp((t - 0.24) / 0.05)))
        f.presence = from.presence * CGFloat(1 - clamp(t / 0.15))
        f.bloom = CGFloat(clamp(t / 0.2) * 0.16 * (1 - clamp((t - 0.22) / 0.06)))
        f.star = CGFloat(hump((t - 0.14) / 0.32, peak: 0.35))
        return f
    }

    private func step(_ dt: Double) -> Bool {
        t += dt
        if burstDue, t >= (opening ? 0.06 : 0.24) {
            burstDue = false
            burstCount += 1
        }
        let done = t >= (opening ? Self.openDuration : Self.closeDuration)
        var next = opening ? Self.opened(at: t) : Self.closed(from: closeFrom, at: t)
        next.bursts = burstCount
        if done { next.closing = false }
        frame = next
        onStep?()
        if done { onSettle?(opening) }
        return !done
    }

    func layout(full: NSRect, edge: OverlayEdge, style: PanelStyle) -> PanelTimelineLayout {
        resting = style
        var shape = style
        shape.sparkle = max(0.0015, frame.sparkle)
        return PanelTimelineLayout(
            rect: full,
            style: shape,
            squash: false,
            hostAlpha: frame.presence,
            glassFade: frame.sparkle > 0.002 ? 1 : 0,
            chromeAlpha: frame.closing ? frame.presence : min(1, frame.sparkle * 1.5),
            bloom: frame.bloom,
            bloomColour: Astral.star
        )
    }

    func placeLights(rect: CGRect, edge: OverlayEdge) {
        astralLights.place(frame, rect: rect, style: resting)
    }
}

/// The light of an Astral panel's coming and going: the star at its heart, the
/// glow on the swelling star's edge, the light along the panel's edges with a
/// star on each tip, and the stardust thrown off.
final class AstralPanelLights {
    let layer = CALayer()
    private let heart = Astral.sparkle(size: 150, colour: Astral.star)
    private let rimHolder = CALayer()
    private let rimMask = CAShapeLayer()
    private let rims = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]
    private let edge = AstralEdgeLight(width: 1.5, tipSize: 58)
    private let burst = CAEmitterLayer()
    private var lastBursts = 0

    init() {
        layer.masksToBounds = false
        rimMask.fillColor = NSColor.black.cgColor
        rimHolder.mask = rimMask
        for (rim, (colour, width)) in zip(rims, [(Astral.rose.withAlphaComponent(0.16), CGFloat(20)),
                                                 (Astral.star.withAlphaComponent(0.45), CGFloat(7)),
                                                 (Astral.white.withAlphaComponent(0.95), CGFloat(1.5))]) {
            rim.fillColor = nil
            rim.strokeColor = colour.cgColor
            rim.lineWidth = width
            rim.lineJoin = .round
            rimHolder.addSublayer(rim)
        }
        rimHolder.opacity = 0
        layer.addSublayer(rimHolder)
        burst.emitterShape = .point
        burst.renderMode = .additive
        burst.birthRate = 0
        burst.emitterCells = Astral.stardust(rate: 300, velocity: 230, lifetime: 0.7, scale: 0.34)
        layer.addSublayer(burst)
        layer.addSublayer(edge.layer)
        heart.opacity = 0
        layer.addSublayer(heart)
    }

    func place(_ frame: AstralPanelMotion.Frame, rect: CGRect, style: PanelStyle) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        heart.position = centre
        heart.opacity = Float(min(1, frame.star * 1.4))
        // it flares wide, like light in a lens
        heart.transform = CATransform3DMakeScale(0.3 + 1.7 * frame.star, 0.3 + 0.9 * frame.star, 1)

        if frame.rim > 0.01, frame.sparkle > 0.004 {
            let local = CGRect(origin: .zero, size: rect.size)
            rimHolder.frame = rect
            rimMask.frame = local
            var whole = style
            whole.sparkle = 1
            rimMask.path = PanelGeometry.path(in: local, style: whole)
            let star = PanelGeometry.sparklePath(in: local, amount: frame.sparkle)
            for rim in rims {
                rim.frame = local
                rim.path = star
            }
            rimHolder.opacity = Float(frame.rim)
        } else {
            rimHolder.opacity = 0
        }

        if frame.runLight > 0.01 || frame.tips > 0.01 {
            edge.layer.frame = CGRect(origin: .zero, size: CGSize(width: 1, height: 1))
            // a panel fastened to an edge has no tips to light
            let tipped = style.flare > 0 && style.attachment == .none
            edge.fit(rect, style: style, tipInset: 2)
            edge.place(head: frame.run, length: 0.45, opacity: frame.runLight)
            edge.light(tips: tipped ? frame.tips : 0)
        } else {
            edge.place(head: 0, length: 0, opacity: 0)
            edge.light(tips: 0)
        }

        burst.emitterPosition = centre
        if frame.bursts > lastBursts {
            burst.birthRate = frame.closing ? 0.4 : 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [burst] in burst.birthRate = 0 }
        }
        lastBursts = frame.bursts
    }

    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        heart.opacity = 0
        rimHolder.opacity = 0
        edge.place(head: 0, length: 0, opacity: 0)
        edge.light(tips: 0)
        burst.birthRate = 0
        CATransaction.commit()
    }
}
