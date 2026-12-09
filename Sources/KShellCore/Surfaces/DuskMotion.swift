import AppKit
import QuartzCore

/// How a Dusk panel comes and goes: it rises, and it sets.
///
/// Opening: a line of afterglow draws out along where the panel's foot will
/// be — the horizon — its reflection shimmering under it, and the panel rises
/// out of it, its top climbing with the content riding up behind it, a hair
/// past its height before it settles. The horizon fades once it's up. About a
/// quarter of a second to use, the glow gone in under half.
/// Closing: the horizon brightens, the panel sets back down into it, and the
/// line draws in and goes out.
final class DuskPanelMotion: PanelTimeline {
    struct Frame: Equatable {
        /// How much of the panel has risen, 0…1 (a hair over while settling).
        var reveal: CGFloat = 0
        /// The horizon's brightness, 0…1.
        var line: CGFloat = 0
        /// How much of the horizon is drawn out, 0…1.
        var span: CGFloat = 0
        /// The content's alpha.
        var presence: CGFloat = 0
        var closing = false
    }

    /// The horizon's beat before the panel rises out of it.
    static let dawn: Double = 0.05
    /// The rise itself.
    static let riseDuration: Double = 0.22
    static let closeDuration: Double = 0.24
    /// Room for the overshoot and the reflection under the horizon.
    static let slack: (out: CGFloat, side: CGFloat) = (18, 12)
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

    init(screen: NSScreen) {
        clock = FrameClock(screen: screen) { [weak self] dt in self?.step(dt) ?? false }
    }

    deinit { clock?.stop() }

    func open() {
        opening = true
        t = 0
        frame = Frame()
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
        duskLights.clear()
    }

    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    /// Ease out with a small overshoot (about 2%).
    private static func backOut(_ x: Double) -> Double {
        let c = clamp(x), s = 1.4
        let u = c - 1
        return 1 + (s + 1) * u * u * u + s * u * u
    }
    private static func easeOut(_ x: Double) -> Double { let c = clamp(x); return 1 - pow(1 - c, 3) }
    private static func easeIn(_ x: Double) -> Double { let c = clamp(x); return c * c * c }

    private func step(_ dt: Double) -> Bool {
        t += dt
        var f = Frame()
        var done = false
        if opening {
            f.span = CGFloat(Self.easeOut(t / 0.14))
            f.reveal = CGFloat(Self.backOut((t - Self.dawn) / Self.riseDuration))
            f.presence = CGFloat(Self.easeOut((t - Self.dawn - 0.02) / 0.14))
            let up = Self.dawn + Self.riseDuration
            f.line = CGFloat(Self.clamp(t / 0.05) * (1 - Self.easeOut((t - up) / 0.2)))
            done = t >= up + 0.2
            if done { f = Frame(reveal: 1, line: 0, span: 1, presence: 1) }
        } else {
            f.closing = true
            f.reveal = closeFrom.reveal * CGFloat(1 - Self.easeIn(t / 0.13))
            f.presence = closeFrom.presence * CGFloat(1 - Self.clamp(t / 0.08))
            f.line = CGFloat(Self.clamp(t / 0.05) * (1 - Self.clamp((t - 0.12) / 0.12)))
            f.span = CGFloat(1 - Self.easeIn((t - 0.1) / 0.14))
            done = t >= Self.closeDuration
            if done { f = Frame() }
        }
        frame = f
        onStep?()
        if done { onSettle?(opening) }
        return !done
    }

    func layout(full: NSRect, edge: OverlayEdge, style: PanelStyle) -> PanelTimelineLayout {
        // always out of the horizon at its foot, whichever edge it hangs off
        let height = max(1.5, full.height * frame.reveal)
        let rect = NSRect(x: full.minX, y: full.minY, width: full.width, height: height)
        return PanelTimelineLayout(
            rect: rect,
            style: style,
            squash: false,
            hostAlpha: frame.presence,
            glassFade: min(1, frame.reveal * 5),
            chromeAlpha: max(frame.presence, frame.closing ? 0 : frame.reveal),
            bloom: frame.line * 0.05,
            bloomColour: Dusk.glow
        )
    }

    func placeLights(rect: CGRect, edge: OverlayEdge) {
        duskLights.place(frame, rect: rect)
    }
}

/// The light of a Dusk panel's rise: the horizon along its foot — rose
/// warming into a bright afterglow in the middle — and its reflection
/// shimmering under it.
final class DuskPanelLights {
    let layer = CALayer()
    private let line = CAGradientLayer()
    private let bloom = CAGradientLayer()
    private let reflection = CAGradientLayer()
    private let ripples: [CAGradientLayer]

    init() {
        layer.masksToBounds = false
        bloom.type = .radial
        bloom.colors = [Dusk.glow.withAlphaComponent(0.55).cgColor, Dusk.rose.withAlphaComponent(0.18).cgColor,
                        Dusk.glow.withAlphaComponent(0).cgColor]
        bloom.locations = [0, 0.4, 1]
        bloom.startPoint = CGPoint(x: 0.5, y: 0.5)
        bloom.endPoint = CGPoint(x: 1, y: 1)
        bloom.opacity = 0
        layer.addSublayer(bloom)

        reflection.colors = [Dusk.glow.withAlphaComponent(0.3).cgColor, Dusk.rose.withAlphaComponent(0.1).cgColor,
                             Dusk.glow.withAlphaComponent(0).cgColor]
        reflection.startPoint = CGPoint(x: 0.5, y: 1)
        reflection.endPoint = CGPoint(x: 0.5, y: 0)
        reflection.opacity = 0
        layer.addSublayer(reflection)

        ripples = (0..<3).map { _ in
            let ripple = CAGradientLayer()
            ripple.colors = [Dusk.moon.withAlphaComponent(0).cgColor, Dusk.glow.withAlphaComponent(0.7).cgColor,
                             Dusk.moon.withAlphaComponent(0).cgColor]
            ripple.startPoint = CGPoint(x: 0, y: 0.5)
            ripple.endPoint = CGPoint(x: 1, y: 0.5)
            ripple.cornerRadius = 0.5
            ripple.opacity = 0
            return ripple
        }
        for ripple in ripples { layer.addSublayer(ripple) }

        line.colors = [Dusk.glow.withAlphaComponent(0).cgColor, Dusk.rose.cgColor, Dusk.moon.cgColor,
                       Dusk.rose.cgColor, Dusk.glow.withAlphaComponent(0).cgColor]
        line.locations = [0, 0.25, 0.5, 0.75, 1]
        line.startPoint = CGPoint(x: 0, y: 0.5)
        line.endPoint = CGPoint(x: 1, y: 0.5)
        line.cornerRadius = 0.75
        line.opacity = 0
        layer.addSublayer(line)
    }

    func place(_ frame: DuskPanelMotion.Frame, rect: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard frame.line > 0.01, frame.span > 0.01 else {
            for sub in [line, bloom, reflection] + ripples { sub.opacity = 0 }
            return
        }
        let width = rect.width * (0.15 + 0.85 * frame.span)
        let y = rect.minY
        line.frame = CGRect(x: rect.midX - width / 2, y: y - 0.75, width: width, height: 1.5)
        line.opacity = Float(frame.line)
        bloom.frame = CGRect(x: rect.midX - width * 0.55, y: y - 18, width: width * 1.1, height: 36)
        bloom.opacity = Float(frame.line * 0.9)
        reflection.frame = CGRect(x: rect.midX - width * 0.4, y: y - 16, width: width * 0.8, height: 16)
        reflection.opacity = Float(frame.line * 0.8)
        // the glitter on the water: shorter and fainter further down,
        // swaying a little as the light changes
        for (index, ripple) in ripples.enumerated() {
            let k = CGFloat(index + 1)
            let w = width * (0.42 - 0.1 * k)
            let sway = sin(Double(frame.line) * 6 + Double(index) * 1.7) * 6
            ripple.frame = CGRect(x: rect.midX - w / 2 + CGFloat(sway), y: y - 3.5 * k - 1, width: w, height: 1)
            ripple.opacity = Float(frame.line * (0.8 - 0.2 * k))
        }
    }

    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for sub in [line, bloom, reflection] + ripples { sub.opacity = 0 }
        CATransaction.commit()
    }
}
