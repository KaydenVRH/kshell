import AppKit
import QuartzCore
import SwiftUI

// MARK: - the bar's sky

/// Behind the bar's widgets: a strip of night sky, cut to the plate.
///
/// The ground warms from evening lavender at the leading end toward the
/// sunset at the trailing one, through nebulae of the three colours; dust
/// and stars over it, a few twinkling; the Plough in the middle; and now and
/// then a meteor falls across it. Nothing moves for good but a few small
/// twinkles at a gentle frame rate.
struct DuskBarSky: NSViewRepresentable {
    let style: PanelStyle?
    let edge: BarEdge

    func makeNSView(context: Context) -> DuskBarSkyView { DuskBarSkyView(style: style, edge: edge) }
    func updateNSView(_ view: DuskBarSkyView, context: Context) {}
}

final class DuskBarSkyView: NSView {
    private let style: PanelStyle?
    private let edge: BarEdge
    private let sky = CALayer()
    private let skyMask = CAShapeLayer()
    private let wash = CAGradientLayer()
    private let clouds: [CAGradientLayer] = [
        Dusk.nebula(Dusk.accent, alpha: 0.2), Dusk.nebula(Dusk.plum, alpha: 0.3), Dusk.nebula(Dusk.rose, alpha: 0.16),
        Dusk.nebula(Dusk.glow, alpha: 0.2),
    ]
    private let dust = CAShapeLayer()
    private var stars: [CALayer] = []
    private let plough = Dusk.ConstellationLayer(Dusk.plough, lineAlpha: 0.3, starSize: 1.5)
    private let night = CALayer()
    /// The stars the ends finish in, lit from within: a soft glow, and a
    /// bright star at the heart of each.
    private let endGlows: [CAGradientLayer] = [CAGradientLayer(), CAGradientLayer()]
    private let endStars: [CALayer] = [Dusk.starLayer(size: 2.6, colour: Dusk.accent.blended(withFraction: 0.5, of: Dusk.moon)!, bright: true),
                                       Dusk.starLayer(size: 2.6, colour: Dusk.glow.blended(withFraction: 0.4, of: Dusk.moon)!, bright: true)]
    /// A hairline round the plate, lavender at the leading end, the afterglow
    /// at the trailing one, so the stars at the ends read.
    private let outline = Dusk.GradientLine(width: 1.2, colours: [
        Dusk.accent.withAlphaComponent(0.85), Dusk.accent.withAlphaComponent(0.35), Dusk.rose.withAlphaComponent(0.3),
        Dusk.glow.withAlphaComponent(0.4), Dusk.glow.withAlphaComponent(0.9),
    ], locations: [0, 0.06, 0.5, 0.94, 1])
    private var fitted: CGSize = .zero
    private var recurring: [Recurring] = []

    init(style: PanelStyle?, edge: BarEdge) {
        self.style = style
        self.edge = edge
        super.init(frame: .zero)
        wantsLayer = true
        skyMask.fillColor = NSColor.black.cgColor
        sky.mask = skyMask
        layer?.addSublayer(sky)
        wash.colors = [Dusk.accent.withAlphaComponent(0.08).cgColor, Dusk.indigo.withAlphaComponent(0.1).cgColor,
                       Dusk.plum.withAlphaComponent(0.12).cgColor, Dusk.rose.withAlphaComponent(0.1).cgColor,
                       Dusk.glow.withAlphaComponent(0.14).cgColor]
        wash.locations = [0, 0.3, 0.6, 0.85, 1]
        wash.startPoint = CGPoint(x: 0, y: 0.5)
        wash.endPoint = CGPoint(x: 1, y: 0.5)
        sky.addSublayer(wash)
        for cloud in clouds { sky.addSublayer(cloud) }
        dust.fillColor = Dusk.moon.withAlphaComponent(0.55).cgColor
        sky.addSublayer(dust)
        sky.addSublayer(plough.layer)
        for (glow, colour) in zip(endGlows, [Dusk.accent, Dusk.glow]) {
            glow.type = .radial
            glow.colors = [Dusk.moon.withAlphaComponent(0.9).cgColor, colour.withAlphaComponent(0.6).cgColor,
                           colour.withAlphaComponent(0.15).cgColor, colour.withAlphaComponent(0).cgColor]
            glow.locations = [0, 0.18, 0.55, 1]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1, y: 1)
            sky.addSublayer(glow)
        }
        for star in endStars { sky.addSublayer(star) }
        sky.addSublayer(outline.layer)
        sky.addSublayer(night)

        // now and then a meteor falls across the sky, between the ones along
        // the foot
        recurring = [
            Recurring(every: 37, after: 11) { [weak self] in
                if Double.random(in: 0..<1) < 0.7 { self?.meteor() }
            },
            // a few stars glint at a time, now and then — not all of them all
            // the time, which kept the bar's glass redrawing for good
            Recurring(every: 9, after: 3) { [weak self] in self?.gust() },
            // and every few minutes a satellite crosses, slowly, blinking
            Recurring(every: 173, after: 47) { [weak self] in self?.satellite() },
        ]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.size != fitted else { return }
        fitted = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let b = bounds
        sky.frame = b
        skyMask.frame = b
        // This view sits a plate's gap in from the bar's leading side (the
        // bar pads its decorations by the gap) but runs the strip's full
        // width, so the strip the plate is cut from starts a gap before it.
        let strip = b.offsetBy(dx: -BarPlate.gap, dy: 0)
        let platePath = style.map { BarPlate.path(in: strip, edge: edge, style: $0) } ?? CGPath(rect: b, transform: nil)
        skyMask.path = platePath
        outline.fit(b, path: platePath)
        if let style, let stars = PanelGeometry.spikeStars(in: BarPlate.rect(in: strip, edge: edge, style: style), style: style) {
            for (index, centre) in [stars.0, stars.1].enumerated() {
                let r = style.spike * 2.2
                endGlows[index].frame = CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2)
                endGlows[index].isHidden = false
                endStars[index].position = centre
                endStars[index].isHidden = false
            }
        } else {
            for layer in endGlows as [CALayer] + endStars { layer.isHidden = true }
        }
        wash.frame = b
        night.frame = b
        let h = b.height
        for (cloud, (x, w)) in zip(clouds, [(0.1, 0.3), (0.36, 0.34), (0.64, 0.3), (0.9, 0.28)] as [(CGFloat, CGFloat)]) {
            cloud.frame = CGRect(x: b.width * x - b.width * w / 2, y: -h * 1.1, width: b.width * w, height: h * 3.2)
        }

        // the stars: dust everywhere, a twinkling few
        let field = Dusk.starField(count: max(60, Int(b.width / 5)), seed: 1729, band: false)
            .map { star -> Dusk.Star in
                var s = star
                s.size = min(s.size, s.tier == 2 ? 2.2 : 1.5)
                return s
            }
        dust.frame = b
        dust.path = Dusk.dustPath(field, in: b)
        for star in stars { star.removeFromSuperlayer() }
        stars = field.filter { $0.tier > 0 }.enumerated().compactMap { index, star in
            guard index % 2 == 0 else { return nil }
            let dot = Dusk.starLayer(size: star.size, colour: star.colour, bright: star.tier == 2)
            dot.position = CGPoint(x: star.point.x * b.width, y: star.point.y * b.height)
            dot.opacity = star.alpha * 0.9
            sky.insertSublayer(dot, below: plough.layer)
            return dot
        }

        // the Plough, in the middle
        let boxH = max(12, h - 12), boxW = boxH * Dusk.plough.aspect
        plough.fit(CGRect(x: b.midX - boxW / 2, y: (h - boxH) / 2, width: boxW, height: boxH))
        if !Motion.reduced { plough.draw(after: 0.6, twinkling: false) }
    }

    /// A gust: a few stars glint once, one after another, and every third
    /// time one of the stars at the ends.
    private var gusts = 0
    private func gust() {
        guard window != nil, !Motion.reduced, !stars.isEmpty else { return }
        gusts += 1
        for k in 0..<3 {
            Dusk.glint(stars.randomElement()!, delay: Double(k) * 0.35)
        }
        if gusts % 3 == 0, let end = endStars.filter({ !$0.isHidden }).randomElement() {
            Dusk.glint(end, delay: 0.5, scale: 1.5)
        }
    }

    /// A satellite: a point of light drifting the length of the bar in half a
    /// minute, glinting now and then as it turns in the sun.
    private func satellite() {
        guard window != nil, !Motion.reduced, bounds.width > 200 else { return }
        let b = bounds
        let dot = CALayer()
        dot.bounds = CGRect(x: 0, y: 0, width: 2, height: 2)
        dot.cornerRadius = 1
        dot.backgroundColor = Dusk.moon.cgColor
        dot.shadowColor = Dusk.moon.cgColor
        dot.shadowRadius = 2
        dot.shadowOpacity = 1
        dot.shadowOffset = .zero
        night.addSublayer(dot)
        let leftward = Bool.random()
        let y0 = CGFloat.random(in: 0.3...0.8) * b.height, y1 = CGFloat.random(in: 0.3...0.8) * b.height
        let duration = 30.0
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: CGPoint(x: leftward ? b.maxX + 4 : -4, y: y0))
        move.toValue = NSValue(point: CGPoint(x: leftward ? -4 : b.maxX + 4, y: y1))
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [0, 0.8, 0.5, 1, 0.4, 0.9, 0.5, 0.8, 0]
        blink.duration = duration
        let group = CAAnimationGroup()
        group.animations = [move, blink]
        group.duration = duration
        group.fillMode = .both
        group.isRemovedOnCompletion = false
        group.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
        dot.add(group, forKey: "pass")
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.2) { dot.removeFromSuperlayer() }
    }

    private func meteor() {
        guard window != nil, bounds.width > 200 else { return }
        let b = bounds
        let x = CGFloat.random(in: 0.15...0.85) * b.width
        let travel = CGFloat.random(in: 60...120)
        Dusk.meteor(in: night, from: CGPoint(x: x, y: b.maxY + 2),
                    to: CGPoint(x: x - travel, y: b.minY - 2), length: 46, width: 1.1, duration: 0.7)
    }
}

// MARK: - the bar's foot

/// Along the bar's foot: lavender through rose into the afterglow, the
/// sunset end brightest; a meteor falling along it every `driftPeriod`, on
/// every display together.
struct DuskBarTrim: NSViewRepresentable {
    /// How far in from each end the line stops (where a starred end begins).
    var inset: CGFloat = 0

    func makeNSView(context: Context) -> NSView {
        let view = DuskBarTrimView()
        view.inset = inset
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class DuskBarTrimView: NSView {
    var inset: CGFloat = 0
    private let line = CAGradientLayer()
    private let glow = CAGradientLayer()
    private var recurring: [Recurring] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        glow.colors = [Dusk.accent.withAlphaComponent(0.2).cgColor, Dusk.rose.withAlphaComponent(0.18).cgColor,
                       Dusk.glow.withAlphaComponent(0.3).cgColor, Dusk.glow.withAlphaComponent(0).cgColor]
        glow.locations = [0, 0.45, 0.8, 1]
        glow.startPoint = CGPoint(x: 0, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(glow)
        line.colors = [Dusk.accent.withAlphaComponent(0.2).cgColor, Dusk.accent.withAlphaComponent(0.75).cgColor,
                       Dusk.rose.withAlphaComponent(0.6).cgColor, Dusk.glow.cgColor, Dusk.glow.withAlphaComponent(0.1).cgColor]
        line.locations = [0, 0.12, 0.5, 0.86, 1]
        line.startPoint = CGPoint(x: 0, y: 0.5)
        line.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(line)

        let period = Dusk.driftPeriod
        recurring = [Recurring(every: period, after: Recurring.untilNext(period)) { [weak self] in self?.fall() }]
    }

    private func fall() {
        guard let layer, bounds.width > 120, window != nil else { return }
        let length = min(240, bounds.width * 0.15)
        Dusk.meteor(in: layer, from: CGPoint(x: inset - 4, y: 4), to: CGPoint(x: bounds.width * 0.8, y: 1),
                    length: length, width: 1.4, duration: 2.2)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let span = max(0, bounds.width - inset * 2)
        line.frame = CGRect(x: inset, y: 0, width: span, height: 1)
        glow.frame = CGRect(x: inset, y: 0, width: span, height: 3)
        glow.opacity = 0.7
        CATransaction.commit()
    }
}

// MARK: - the focused workspace: a planet

/// Behind the focused workspace's number: a small planet — a dark world lit
/// from the sunset side, its atmosphere glowing — with a tilted ring round it
/// and a moon on the ring. It glides to each new workspace, and as it lands
/// the moon swings a quarter of the way round its orbit and settles.
struct DuskPlanet: View {
    let colour: Color

    @State private var swing: Double = -0.35

    var body: some View {
        GeometryReader { geo in
            let d: CGFloat = 19
            let centre = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                // the ring's far half, behind the world
                Ellipse()
                    .trim(from: 0.5, to: 1)
                    .stroke(LinearGradient(colors: [Color(nsColor: Dusk.accent).opacity(0.25),
                                                    Color(nsColor: Dusk.glow).opacity(0.55)],
                                           startPoint: .leading, endPoint: .trailing), lineWidth: 1)
                    .frame(width: d * 1.7, height: d * 0.42)
                    .rotationEffect(.degrees(-16))
                // the world: lit from the sunset side, its atmosphere glowing
                Circle()
                    .fill(RadialGradient(colors: [Color(nsColor: Dusk.plum), Color(nsColor: Dusk.indigo),
                                                  Color(nsColor: Dusk.ground)],
                                         center: UnitPoint(x: 0.7, y: 0.3), startRadius: 0, endRadius: d * 0.75))
                    .overlay(Circle().stroke(LinearGradient(colors: [Color(nsColor: Dusk.glow), colour,
                                                                     Color(nsColor: Dusk.accent).opacity(0.3)],
                                                            startPoint: .topTrailing, endPoint: .bottomLeading),
                                             lineWidth: 1.2))
                    .shadow(color: Color(nsColor: Dusk.accent).opacity(0.55), radius: 5)
                    .frame(width: d, height: d)
                // the ring's near half, in front
                Ellipse()
                    .trim(from: 0, to: 0.5)
                    .stroke(LinearGradient(colors: [Color(nsColor: Dusk.accent).opacity(0.6),
                                                    Color(nsColor: Dusk.glow).opacity(0.9)],
                                           startPoint: .leading, endPoint: .trailing), lineWidth: 1.1)
                    .frame(width: d * 1.7, height: d * 0.42)
                    .rotationEffect(.degrees(-16))
                // the moon on its orbit
                Circle()
                    .fill(Color(nsColor: Dusk.moon))
                    .shadow(color: Color(nsColor: Dusk.moon).opacity(0.9), radius: 2.5)
                    .frame(width: 3.2, height: 3.2)
                    .position(Self.orbit(centre: centre, a: d * 0.85, b: d * 0.21, tilt: -16, at: swing))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !Motion.reduced else {
                swing = 0
                return
            }
            withAnimation(.spring(response: 0.7, dampingFraction: 0.7)) { swing = 0.12 }
        }
    }

    /// A point on the tilted orbit, `at` turns round from its near trailing side.
    static func orbit(centre: CGPoint, a: CGFloat, b: CGFloat, tilt: Double, at: Double) -> CGPoint {
        let angle = at * 2 * .pi
        let x = a * CGFloat(cos(angle)), y = b * CGFloat(sin(angle))
        let t = tilt * .pi / 180
        return CGPoint(x: centre.x + x * CGFloat(cos(t)) - y * CGFloat(sin(t)),
                       y: centre.y + x * CGFloat(sin(t)) + y * CGFloat(cos(t)))
    }
}

// MARK: - tonight's moon

/// Tonight's moon, in its real phase: the lit part in moonlight, the rest
/// the old moon, faint. Waxing it's lit from the right, waning from the left,
/// as it looks from the northern hemisphere.
struct DuskMoonPhase: View {
    let size: CGFloat
    var date = Date()

    /// Where in its month the moon is, 0…1: 0 new, 0.25 first quarter, 0.5
    /// full, 0.75 last quarter.
    static func phase(at date: Date) -> Double {
        // a new moon: 2000-01-06 18:14 UTC
        let reference = Date(timeIntervalSince1970: 947_182_440)
        let synodic = 29.530588853 * 86_400
        let p = date.timeIntervalSince(reference).truncatingRemainder(dividingBy: synodic) / synodic
        return p < 0 ? p + 1 : p
    }

    var body: some View {
        let p = Self.phase(at: date)
        ZStack {
            // the old moon, faint in earthshine, a little glow round it
            Circle()
                .fill(RadialGradient(colors: [Color(nsColor: Dusk.accent).opacity(0.42), Color(nsColor: Dusk.indigo)],
                                     center: UnitPoint(x: 0.35, y: 0.35), startRadius: 0, endRadius: size * 0.7))
                .shadow(color: Color(nsColor: Dusk.accent).opacity(0.6), radius: size * 0.25)
            MoonLitShape(phase: p)
                .fill(Color(nsColor: Dusk.moon))
                .shadow(color: Color(nsColor: Dusk.glow).opacity(0.8), radius: size * 0.22)
            Circle().stroke(LinearGradient(colors: [Color(nsColor: Dusk.moon).opacity(0.7), Color(nsColor: Dusk.accent).opacity(0.4)],
                                           startPoint: .topTrailing, endPoint: .bottomLeading), lineWidth: 0.8)
        }
        .frame(width: size, height: size)
        .help(Self.name(p))
    }

    static func name(_ p: Double) -> String {
        switch p {
        case ..<0.03, 0.97...: return "New moon"
        case ..<0.22: return "Waxing crescent"
        case ..<0.28: return "First quarter"
        case ..<0.47: return "Waxing gibbous"
        case ..<0.53: return "Full moon"
        case ..<0.72: return "Waning gibbous"
        case ..<0.78: return "Last quarter"
        default: return "Waning crescent"
        }
    }
}

/// The lit part of the moon at `phase`, between its limb and the terminator.
struct MoonLitShape: Shape {
    let phase: Double

    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let waxing = phase < 0.5
        // the terminator: x = c.x + k·h(y), where h is the limb's half-width
        let k = CGFloat(cos(2 * .pi * (waxing ? phase : phase - 0.5)))
        let steps = 24
        var path = Path()
        // down the lit limb, then back up the terminator
        for i in 0...steps {
            let y = -r + 2 * r * CGFloat(i) / CGFloat(steps)
            let h = sqrt(max(0, r * r - y * y))
            let x = waxing ? h : -h
            let p = CGPoint(x: c.x + x, y: c.y + y)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        for i in stride(from: steps, through: 0, by: -1) {
            let y = -r + 2 * r * CGFloat(i) / CGFloat(steps)
            let h = sqrt(max(0, r * r - y * y))
            path.addLine(to: CGPoint(x: c.x + k * h, y: c.y + y))
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - switching workspaces: warp

/// Behind the windows as a workspace switch slides them: the stars streaming
/// past, longer and brighter the faster the windows go, on three depths.
final class DuskWarp {
    let layer = CALayer()
    private var streaks: [(layer: CAGradientLayer, depth: CGFloat, y: CGFloat)] = []
    private var offsets: [CGFloat] = []
    private let width: CGFloat
    /// The way the bright ends point (set once per direction, not per frame).
    private var facing: CGFloat = 0
    /// Streaks are drawn this long and stretched by their transform, so a
    /// change of speed never re-renders a gradient.
    private static let unit: CGFloat = 100

    init(bounds: CGRect) {
        width = bounds.width
        layer.frame = bounds
        var rng = Dusk.Random(UInt64(bounds.width * 7 + bounds.height))
        for index in 0..<90 {
            let depth: CGFloat = index % 3 == 0 ? 1 : index % 3 == 1 ? 0.6 : 0.3
            let colour = index % 5 == 0 ? Dusk.glow : index % 4 == 0 ? Dusk.accent : index % 7 == 0 ? Dusk.rose : Dusk.moon
            let streak = CAGradientLayer()
            let thick = 0.8 + depth * 1.2
            streak.bounds = CGRect(x: 0, y: 0, width: Self.unit, height: thick)
            streak.cornerRadius = thick / 2
            streak.colors = [colour.withAlphaComponent(0).cgColor, colour.withAlphaComponent(0.75).cgColor,
                             Dusk.moon.cgColor]
            streak.locations = [0, 0.75, 1]
            streak.startPoint = CGPoint(x: 0, y: 0.5)
            streak.endPoint = CGPoint(x: 1, y: 0.5)
            streak.opacity = 0
            let y = rng.range(0, bounds.height)
            streak.position = CGPoint(x: rng.range(0, bounds.width), y: y)
            layer.addSublayer(streak)
            streaks.append((streak, depth, y))
            offsets.append(streak.position.x)
        }
    }

    /// The windows are moving `speed` screen-widths a second toward `sign`
    /// (+1 right, -1 left).
    func update(speed: CGFloat, sign: CGFloat, dt: Double) {
        let s = min(5, abs(speed))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let turn = sign != facing
        facing = sign
        for (index, item) in streaks.enumerated() {
            var x = offsets[index] + sign * s * width * item.depth * 0.5 * CGFloat(dt)
            let length = 6 + s * 150 * item.depth
            if x > width + length { x -= width + length * 2 }
            if x < -length { x += width + length * 2 }
            offsets[index] = x
            item.layer.position = CGPoint(x: x, y: item.y)
            item.layer.transform = CATransform3DMakeScale(length / Self.unit, 1, 1)
            if turn {
                // the gradient's bright end leads
                item.layer.startPoint = CGPoint(x: sign > 0 ? 0 : 1, y: 0.5)
                item.layer.endPoint = CGPoint(x: sign > 0 ? 1 : 0, y: 0.5)
            }
            item.layer.opacity = Float(min(1, s * 0.45) * (0.35 + 0.65 * item.depth))
        }
        CATransaction.commit()
    }
}

/// A window's comet tail as a workspace switch slides it: a wedge of
/// lavender warming to rose and the afterglow, streaming off its trailing
/// side, as long as it is fast.
final class DuskCometTail {
    let layer = CAGradientLayer()
    private let wedge = CAShapeLayer()
    /// The window size and direction the wedge was drawn for; it's drawn
    /// `unit` long and stretched by the layer's transform after that.
    private var drawn: (CGSize, Bool)?
    private static let unit: CGFloat = 100

    init() {
        layer.colors = [Dusk.moon.withAlphaComponent(0.3).cgColor, Dusk.accent.withAlphaComponent(0.2).cgColor,
                        Dusk.rose.withAlphaComponent(0.09).cgColor, Dusk.glow.withAlphaComponent(0).cgColor]
        layer.locations = [0, 0.3, 0.65, 1]
        wedge.fillColor = NSColor.black.cgColor
        layer.mask = wedge
        layer.opacity = 0
    }

    /// For a window `size` big moving at `pace` screen-widths a second
    /// (positive to the right).
    func update(size: CGSize, pace: CGFloat) {
        let reach = min(240, abs(pace) * 80)
        guard reach > 4 else {
            layer.opacity = 0
            return
        }
        let right = pace > 0
        let h = size.height * 0.6
        // stretched out from the window's trailing edge
        layer.transform = CATransform3DMakeScale(reach / Self.unit, 1, 1)
        layer.opacity = Float(min(0.85, abs(pace) * 0.4))
        if let (s, r) = drawn, s == size, r == right { return }
        drawn = (size, right)
        let unitLength = Self.unit
        layer.transform = CATransform3DIdentity
        layer.anchorPoint = CGPoint(x: right ? 1 : 0, y: 0.5)
        layer.frame = CGRect(x: right ? -unitLength : size.width, y: (size.height - h) / 2, width: unitLength, height: h)
        layer.transform = CATransform3DMakeScale(reach / Self.unit, 1, 1)
        layer.startPoint = CGPoint(x: right ? 1 : 0, y: 0.5)
        layer.endPoint = CGPoint(x: right ? 0 : 1, y: 0.5)
        let length = unitLength
        let path = CGMutablePath()
        if right {
            path.move(to: CGPoint(x: length, y: 0))
            path.addCurve(to: CGPoint(x: 0, y: h * 0.48), control1: CGPoint(x: length * 0.5, y: h * 0.08),
                          control2: CGPoint(x: length * 0.2, y: h * 0.42))
            path.addLine(to: CGPoint(x: 0, y: h * 0.52))
            path.addCurve(to: CGPoint(x: length, y: h), control1: CGPoint(x: length * 0.2, y: h * 0.58),
                          control2: CGPoint(x: length * 0.5, y: h * 0.92))
        } else {
            path.move(to: CGPoint(x: 0, y: 0))
            path.addCurve(to: CGPoint(x: length, y: h * 0.48), control1: CGPoint(x: length * 0.5, y: h * 0.08),
                          control2: CGPoint(x: length * 0.8, y: h * 0.42))
            path.addLine(to: CGPoint(x: length, y: h * 0.52))
            path.addCurve(to: CGPoint(x: 0, y: h), control1: CGPoint(x: length * 0.8, y: h * 0.58),
                          control2: CGPoint(x: length * 0.5, y: h * 0.92))
        }
        path.closeSubpath()
        wedge.frame = layer.bounds
        wedge.path = path
    }
}
