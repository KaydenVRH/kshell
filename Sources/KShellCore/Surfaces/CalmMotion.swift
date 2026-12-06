import AppKit
import QuartzCore

/// How a calm panel comes and goes.
///
/// Opening: it fades up while growing out of 96% of its size and rising a
/// few points off the edge it belongs to, overshooting by a hair before it
/// settles — about a seventh of a second. Closing: it sinks back, shrinks a
/// little and fades, in under a tenth. No light, no particles.
final class CalmPanelMotion: PanelTimeline {
    struct Frame: Equatable {
        /// Scale about the panel's centre.
        var scale: CGFloat = 0.96
        /// How far it still has to travel toward where it rests, in points.
        var lift: CGFloat = 8
        /// The content's and glass's alpha.
        var presence: CGFloat = 0
    }

    static let openDuration: Double = 0.15
    static let closeDuration: Double = 0.09
    /// Room for the overshoot.
    static let slack: (out: CGFloat, side: CGFloat) = (12, 8)
    var slack: (out: CGFloat, side: CGFloat) { Self.slack }

    private(set) var frame = Frame()
    var onStep: (() -> Void)?
    var onSettle: ((Bool) -> Void)?
    let lights = CALayer()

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
    }

    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    /// Ease out with a small overshoot (about 1.5%).
    private static func backOut(_ x: Double) -> Double {
        let c = clamp(x), s = 1.2
        let u = c - 1
        return 1 + (s + 1) * u * u * u + s * u * u
    }
    private static func easeIn(_ x: Double) -> Double { let c = clamp(x); return c * c }
    private static func easeOut(_ x: Double) -> Double { let c = clamp(x); return 1 - (1 - c) * (1 - c) }

    private func step(_ dt: Double) -> Bool {
        t += dt
        var f = Frame()
        var done = false
        if opening {
            let k = CGFloat(Self.backOut(t / Self.openDuration))
            f.scale = 0.96 + 0.04 * k
            f.lift = 8 * (1 - k)
            f.presence = CGFloat(Self.easeOut(t / (Self.openDuration * 0.6)))
            done = t >= Self.openDuration
            if done { f = Frame(scale: 1, lift: 0, presence: 1) }
        } else {
            let k = CGFloat(Self.easeIn(t / Self.closeDuration))
            f.scale = closeFrom.scale - 0.03 * k
            f.lift = closeFrom.lift + 6 * k
            f.presence = closeFrom.presence * (1 - CGFloat(Self.clamp(t / Self.closeDuration)))
            done = t >= Self.closeDuration
            if done { f = Frame(scale: 0.97, lift: 6, presence: 0) }
        }
        frame = f
        onStep?()
        if done { onSettle?(opening) }
        return !done
    }

    func layout(full: NSRect, edge: OverlayEdge, style: PanelStyle) -> PanelTimelineLayout {
        let w = full.width * frame.scale, h = full.height * frame.scale
        var rect = NSRect(x: full.midX - w / 2, y: full.midY - h / 2, width: w, height: h)
        // toward the edge it belongs to, still to come
        switch edge {
        case .bottom: rect.origin.y -= frame.lift
        case .top: rect.origin.y += frame.lift
        case .leading: rect.origin.x -= frame.lift
        case .trailing: rect.origin.x += frame.lift
        }
        return PanelTimelineLayout(
            rect: rect,
            style: style,
            squash: true,
            hostAlpha: frame.presence,
            glassFade: min(1, frame.presence * 1.4),
            chromeAlpha: frame.presence
        )
    }

    func placeLights(rect: CGRect, edge: OverlayEdge) {}
}
