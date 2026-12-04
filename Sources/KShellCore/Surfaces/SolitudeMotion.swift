import AppKit
import QuartzCore

/// How a Solitude panel comes and goes: snapped open, and shut.
///
/// Opening: an ember hairline strikes along the panel's edge for an instant,
/// then the panel snaps out of it to its full depth — fast, a hard ease-out,
/// no overshoot — the ember riding its far edge and going out as it lands.
/// Closing: it shuts back into the hairline and the hairline goes out. No
/// glow, no particles; the whole thing is over in a blink.
final class SolitudePanelMotion: PanelTimeline {
    struct Frame: Equatable {
        /// How far out the panel is, 0…1.
        var depth: CGFloat = 0
        /// The ember hairline at its far edge, 0…1.
        var line: CGFloat = 0
        /// The content's alpha.
        var presence: CGFloat = 0
        var closing = false
    }

    /// The hairline's beat before the panel snaps out of it.
    static let strike: Double = 0.03
    /// The snap itself.
    static let snap: Double = 0.12
    static let closeDuration: Double = 0.12
    /// Room for the hairline's glow.
    static let slack: (out: CGFloat, side: CGFloat) = (10, 10)
    var slack: (out: CGFloat, side: CGFloat) { Self.slack }

    private(set) var frame = Frame()
    var onStep: (() -> Void)?
    var onSettle: ((Bool) -> Void)?
    private let solitudeLights = SolitudePanelLights()
    var lights: CALayer { solitudeLights.layer }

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
        frame = Frame(line: 1)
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
        solitudeLights.clear()
    }

    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    /// Hard out: most of the way there almost at once.
    private static func snapOut(_ x: Double) -> Double { let c = clamp(x); return c >= 1 ? 1 : 1 - pow(2, -10 * c) }
    private static func snapIn(_ x: Double) -> Double { let c = clamp(x); return c * c * c }

    private func step(_ dt: Double) -> Bool {
        t += dt
        var f = Frame()
        var done = false
        if opening {
            let snapped = t - Self.strike
            f.depth = CGFloat(Self.snapOut(snapped / Self.snap))
            f.presence = CGFloat(Self.clamp((t - 0.05) / 0.07))
            // lit through the snap, out once it has landed
            f.line = CGFloat(1 - Self.clamp((t - Self.strike - Self.snap) / 0.14))
            done = t >= Self.strike + Self.snap + 0.14
            if done { f = Frame(depth: 1, line: 0, presence: 1) }
        } else {
            f.closing = true
            f.depth = closeFrom.depth * CGFloat(1 - Self.snapIn(t / 0.07))
            f.presence = closeFrom.presence * CGFloat(1 - Self.clamp(t / 0.05))
            f.line = CGFloat(Self.clamp(t / 0.03) * (1 - Self.clamp((t - 0.07) / 0.05)))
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
        let depth = max(1.5, fullDepth * frame.depth)
        let rect: NSRect
        switch edge {
        case .bottom: rect = NSRect(x: full.minX, y: full.minY, width: full.width, height: depth)
        case .top: rect = NSRect(x: full.minX, y: full.maxY - depth, width: full.width, height: depth)
        case .leading: rect = NSRect(x: full.minX, y: full.minY, width: depth, height: full.height)
        case .trailing: rect = NSRect(x: full.maxX - depth, y: full.minY, width: depth, height: full.height)
        }
        return PanelTimelineLayout(
            rect: rect,
            style: style,
            squash: false,
            hostAlpha: frame.presence,
            glassFade: min(1, frame.depth * 6),
            chromeAlpha: max(frame.presence, frame.closing ? 0 : frame.depth),
            bloom: frame.line * 0.05,
            bloomColour: Solitude.ember
        )
    }

    func placeLights(rect: CGRect, edge: OverlayEdge) {
        solitudeLights.place(frame, rect: rect, edge: edge)
    }
}

/// The light of a Solitude panel's snap: one ember hairline along its far
/// edge.
final class SolitudePanelLights {
    let layer = CALayer()
    private let line = CALayer()

    init() {
        layer.masksToBounds = false
        line.backgroundColor = Solitude.ember.cgColor
        line.shadowColor = Solitude.ember.cgColor
        line.shadowRadius = 4
        line.shadowOpacity = 0.8
        line.shadowOffset = .zero
        line.opacity = 0
        layer.addSublayer(line)
    }

    func place(_ frame: SolitudePanelMotion.Frame, rect: CGRect, edge: OverlayEdge) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard frame.line > 0.01 else {
            line.opacity = 0
            return
        }
        // the edge furthest from the one it grows out of
        let thickness: CGFloat = 1.5
        switch edge {
        case .top: line.frame = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: thickness)
        case .bottom: line.frame = CGRect(x: rect.minX, y: rect.maxY - thickness, width: rect.width, height: thickness)
        case .leading: line.frame = CGRect(x: rect.maxX - thickness, y: rect.minY, width: thickness, height: rect.height)
        case .trailing: line.frame = CGRect(x: rect.minX, y: rect.minY, width: thickness, height: rect.height)
        }
        line.shadowPath = CGPath(rect: line.bounds, transform: nil)
        line.backgroundColor = Solitude.ember.cgColor
        line.shadowColor = Solitude.ember.cgColor
        line.opacity = Float(frame.line)
    }

    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.opacity = 0
        CATransaction.commit()
    }
}
