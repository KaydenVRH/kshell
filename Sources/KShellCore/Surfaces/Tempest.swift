import AppKit
import QuartzCore
import SwiftUI

/// The Tempest theme: a thunderstorm over a black sea.
///
/// Electric blue and the white-violet of a lightning flash on a night sky,
/// plasma violet in the glow, bolt yellow for the strike itself. Every
/// panel's border is live current — a jagged line twitching round its
/// outline, arcs now and then leaping across a corner, sheet lightning
/// flaring inside. Panels arrive by lightning — a bolt comes down onto the
/// spot, a shockwave rings out and the panel is there with its edges
/// crackling — and leave by discharging back up as a bolt. The frame and
/// the bar surge with current when the storm stirs; rain streaks down behind
/// the windows while forks of lightning light the sky; the pointer crackles;
/// and switching to the theme brings the storm in with a downpour and a
/// volley of great strikes.
///
/// The always-on pieces (frame, bar) move together on the wall clock
/// (`gustPeriod`) and are still in between, so the displays rest; panels,
/// which are only up while in use, crackle the whole time they're open.
public enum Tempest {
    public private(set) static var active = false
    /// Electric blue, the colour of the charge (the theme's accent).
    static var volt = NSColor(red: 0.36, green: 0.66, blue: 1, alpha: 1)
    /// The flash: white with a violet cast (the highlight).
    static var flash = NSColor(red: 0.93, green: 0.95, blue: 1, alpha: 1)
    /// Bolt yellow (the theme's `mid`).
    static var bolt = NSColor(red: 1, green: 0.88, blue: 0.3, alpha: 1)
    /// Plasma violet: the haze round a strike (the accent, turned a step
    /// round the colour wheel, so a variant's haze follows its charge).
    static var plasma = NSColor(red: 0.66, green: 0.45, blue: 1, alpha: 1)
    /// The storm, at night (the theme's background, opaque).
    static var slate = NSColor(red: 0.02, green: 0.03, blue: 0.08, alpha: 1)

    /// How deep a resting panel's bolt fracture is (see `PanelStyle.bolt`).
    static let panelBolt: CGFloat = 10
    /// How often the storm stirs; shared so every display rests at once.
    static let gustPeriod: TimeInterval = 20

    public static func isTempest(_ theme: Theme) -> Bool {
        theme.effects == "tempest" || theme.name?.lowercased() == "tempest"
    }

    /// Follow the theme; true when the storm has just broken.
    @discardableResult
    static func update(for theme: Theme) -> Bool {
        let was = active
        active = isTempest(theme)
        if let colour = theme.accent?.nsColor { volt = colour }
        if let colour = theme.highlight?.nsColor { flash = colour }
        if let colour = theme.mid?.nsColor { bolt = colour }
        if let colour = theme.accent?.nsColor.usingColorSpace(.sRGB) {
            let hue = (colour.hueComponent + 0.13).truncatingRemainder(dividingBy: 1)
            plasma = NSColor(hue: hue, saturation: 0.55, brightness: 1, alpha: 1)
        }
        if let colour = theme.background?.nsColor { slate = colour.withAlphaComponent(1) }
        return active && !was
    }

    // MARK: lightning

    /// A small deterministic random source, so a seed draws the same bolt.
    struct Dice {
        private var state: UInt64
        init(_ seed: Int) { state = UInt64(truncatingIfNeeded: seed) &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407 }
        mutating func next() -> CGFloat {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat((state >> 33) & 0xffffff) / CGFloat(0xffffff)
        }
    }

    /// The points of a jagged run from `a` to `b`: the midpoint of every
    /// segment pushed sideways, again and again.
    static func jag(from a: CGPoint, to b: CGPoint, roughness: CGFloat, depth: Int, dice: inout Dice) -> [CGPoint] {
        var points = [a, b]
        var spread = hypot(b.x - a.x, b.y - a.y) * roughness
        for _ in 0..<depth {
            var next: [CGPoint] = [points[0]]
            for i in 1..<points.count {
                let p = points[i - 1], q = points[i]
                let length = max(0.001, hypot(q.x - p.x, q.y - p.y))
                let normal = CGPoint(x: -(q.y - p.y) / length, y: (q.x - p.x) / length)
                let push = (dice.next() - 0.5) * spread
                next.append(CGPoint(x: (p.x + q.x) / 2 + normal.x * push, y: (p.y + q.y) / 2 + normal.y * push))
                next.append(q)
            }
            points = next
            spread *= 0.55
        }
        return points
    }

    /// A bolt of lightning from `a` to `b`, with forks off it.
    static func lightning(from a: CGPoint, to b: CGPoint, seed: Int, roughness: CGFloat = 0.32,
                          forks: Int = 3) -> CGPath {
        var dice = Dice(seed)
        let path = CGMutablePath()
        let main = jag(from: a, to: b, roughness: roughness, depth: 6, dice: &dice)
        path.addLines(between: main)
        let length = hypot(b.x - a.x, b.y - a.y)
        let heading = atan2(b.y - a.y, b.x - a.x)
        for _ in 0..<forks {
            let at = main[Int(dice.next() * CGFloat(main.count - 8)) + 2]
            let turn = (dice.next() > 0.5 ? 1 : -1) * (0.4 + dice.next() * 0.5)
            let reach = length * (0.12 + dice.next() * 0.2)
            let end = CGPoint(x: at.x + reach * cos(heading + turn), y: at.y + reach * sin(heading + turn))
            path.addLines(between: jag(from: at, to: end, roughness: roughness * 1.1, depth: 4, dice: &dice))
        }
        return path
    }

    /// Arcs of current crawling over part of an outline: the outline's points
    /// jittered sideways, a few separate runs of it. In `rect`'s space.
    static func arcs(round rect: CGRect, seed: Int, runs: Int, amplitude: CGFloat) -> CGPath {
        var dice = Dice(seed)
        let path = CGMutablePath()
        let perimeter = 2 * (rect.width + rect.height)
        guard perimeter > 0 else { return path }
        func point(at s: CGFloat) -> (CGPoint, CGPoint) {
            var d = s.truncatingRemainder(dividingBy: perimeter)
            if d < 0 { d += perimeter }
            if d < rect.width { return (CGPoint(x: rect.minX + d, y: rect.minY), CGPoint(x: 0, y: -1)) }
            d -= rect.width
            if d < rect.height { return (CGPoint(x: rect.maxX, y: rect.minY + d), CGPoint(x: 1, y: 0)) }
            d -= rect.height
            if d < rect.width { return (CGPoint(x: rect.maxX - d, y: rect.maxY), CGPoint(x: 0, y: 1)) }
            d -= rect.width
            return (CGPoint(x: rect.minX, y: rect.maxY - d), CGPoint(x: -1, y: 0))
        }
        for _ in 0..<runs {
            let start = dice.next() * perimeter
            let length = 40 + dice.next() * 90
            var s: CGFloat = 0
            var first = true
            while s <= length {
                let (p, normal) = point(at: start + s)
                let push = (dice.next() - 0.35) * amplitude
                let q = CGPoint(x: p.x + normal.x * push, y: p.y + normal.y * push)
                if first { path.move(to: q); first = false } else { path.addLine(to: q) }
                s += 5 + dice.next() * 7
            }
        }
        return path
    }

    // MARK: live current

    /// Points every `step` along `path` (its first subpath), curves flattened.
    static func outline(of path: CGPath, step: CGFloat = 6) -> (points: [CGPoint], closed: Bool) {
        var corners: [CGPoint] = []
        var closed = false
        var started = false
        path.applyWithBlock { element in
            let e = element.pointee
            let last = corners.last ?? .zero
            switch e.type {
            case .moveToPoint:
                guard !started else { return }
                started = true
                corners.append(e.points[0])
            case .addLineToPoint:
                corners.append(e.points[0])
            case .addQuadCurveToPoint:
                let c = e.points[0], q = e.points[1]
                for i in 1...6 {
                    let t = CGFloat(i) / 6, u = 1 - t
                    corners.append(CGPoint(x: u * u * last.x + 2 * u * t * c.x + t * t * q.x,
                                           y: u * u * last.y + 2 * u * t * c.y + t * t * q.y))
                }
            case .addCurveToPoint:
                let c1 = e.points[0], c2 = e.points[1], q = e.points[2]
                for i in 1...8 {
                    let t = CGFloat(i) / 8, u = 1 - t
                    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                    corners.append(CGPoint(x: a * last.x + b * c1.x + c * c2.x + d * q.x,
                                           y: a * last.y + b * c1.y + c * c2.y + d * q.y))
                }
            case .closeSubpath:
                closed = true
            @unknown default:
                break
            }
        }
        guard corners.count > 1 else { return (corners, closed) }
        if closed, let first = corners.first { corners.append(first) }
        // resample evenly, keeping the corners so the shape stays sharp
        var points: [CGPoint] = [corners[0]]
        for i in 1..<corners.count {
            let a = corners[i - 1], b = corners[i]
            let length = hypot(b.x - a.x, b.y - a.y)
            let n = max(1, Int(length / step))
            for k in 1...n {
                let t = CGFloat(k) / CGFloat(n)
                points.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return (points, closed)
    }

    /// The outline as live current: every point pushed sideways at random,
    /// gently along most of it and hard in a few kinks, a spur or two
    /// spitting off it.
    static func twitch(_ points: [CGPoint], closed: Bool, seed: Int, amplitude: CGFloat,
                       spurs: Int = 2) -> CGPath {
        var dice = Dice(seed)
        let path = CGMutablePath()
        let n = points.count
        guard n > 2 else { return path }
        // where the current kinks hard this frame
        let kinks = (0..<3).map { _ in (at: Int(dice.next() * CGFloat(n)), reach: 2 + Int(dice.next() * 5)) }
        var shifted: [CGPoint] = []
        shifted.reserveCapacity(n)
        for i in 0..<n {
            let before = points[(i - 1 + n) % n], after = points[(i + 1) % n]
            let length = max(0.001, hypot(after.x - before.x, after.y - before.y))
            let normal = CGPoint(x: -(after.y - before.y) / length, y: (after.x - before.x) / length)
            var push = (dice.next() - 0.5) * amplitude
            for kink in kinks where abs(i - kink.at) <= kink.reach {
                push *= 2.6
            }
            if (!closed && (i == 0 || i == n - 1)) || (closed && i == n - 1) {
                shifted.append(closed ? shifted[0] : points[i])
            } else {
                shifted.append(CGPoint(x: points[i].x + normal.x * push, y: points[i].y + normal.y * push))
            }
        }
        path.addLines(between: shifted)
        for _ in 0..<spurs {
            let i = Int(dice.next() * CGFloat(n - 2)) + 1
            let p = shifted[i], before = points[i - 1], after = points[min(n - 1, i + 1)]
            let length = max(0.001, hypot(after.x - before.x, after.y - before.y))
            // inward or outward, a short jagged run
            let side: CGFloat = dice.next() > 0.5 ? 1 : -1
            let along = CGPoint(x: (after.x - before.x) / length, y: (after.y - before.y) / length)
            let reach = 6 + dice.next() * 12
            let end = CGPoint(x: p.x + (-along.y * side + along.x * 0.6) * reach,
                              y: p.y + (along.x * side + along.y * 0.6) * reach)
            path.addLines(between: jag(from: p, to: end, roughness: 0.4, depth: 3, dice: &dice))
        }
        return path
    }

    /// A short chain of current leaping between two points on an outline,
    /// across a corner or a stretch of edge.
    static func leap(_ points: [CGPoint], seed: Int) -> (path: CGPath, ends: (CGPoint, CGPoint))? {
        var dice = Dice(seed)
        guard points.count > 24 else { return nil }
        let a = Int(dice.next() * CGFloat(points.count - 1))
        let span = 8 + Int(dice.next() * 16)
        let b = (a + span) % (points.count - 1)
        let from = points[a], to = points[b]
        let path = lightning(from: from, to: to, seed: seed &* 31, roughness: 0.45, forks: 1)
        return (path, (from, to))
    }

    /// Plays `frames` in turn, holding each, forever: current twitching,
    /// all of it on the render server.
    static func twitching(_ frames: [CGPath], every interval: CFTimeInterval) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: "path")
        a.values = frames
        a.calculationMode = .discrete
        a.duration = interval * Double(frames.count)
        a.repeatCount = .infinity
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 20, preferred: Float(1 / interval))
        return a
    }

    /// A light that can't keep steady: discrete levels, forever.
    static func stutter(_ levels: [Float], duration: CFTimeInterval) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: "opacity")
        a.values = levels
        a.calculationMode = .discrete
        a.duration = duration
        a.repeatCount = .infinity
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 20, preferred: 15)
        return a
    }

    // MARK: images

    /// A spark: a hard white point with four short rays.
    static let spark: CGImage = {
        let size: CGFloat = 18
        let ctx = CGContext(
            data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let c = size / 2
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.2)
        ctx.setLineCap(.round)
        for a in stride(from: CGFloat(0.3), to: .pi * 2, by: .pi / 2) {
            ctx.move(to: CGPoint(x: c + 2 * cos(a), y: c + 2 * sin(a)))
            ctx.addLine(to: CGPoint(x: c + 7 * cos(a + 0.25), y: c + 7 * sin(a + 0.25)))
        }
        ctx.strokePath()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: c - 2, y: c - 2, width: 4, height: 4))
        return ctx.makeImage()!
    }()

    /// An electrode: a hard white point in a halo of the charge's colour
    /// (drawn again when a variant changes it).
    static var node: CGImage {
        if let baked = nodeBaked, baked.colour == volt { return baked.image }
        let image = drawNode()
        nodeBaked = (volt, image)
        return image
    }
    private static var nodeBaked: (colour: NSColor, image: CGImage)?

    private static func drawNode() -> CGImage {
        let size: CGFloat = 32
        let ctx = CGContext(
            data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let c = CGPoint(x: size / 2, y: size / 2)
        let halo = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [NSColor.white.cgColor, volt.withAlphaComponent(0.6).cgColor,
                                       plasma.withAlphaComponent(0).cgColor] as CFArray,
                              locations: [0, 0.18, 1])!
        ctx.drawRadialGradient(halo, startCenter: c, startRadius: 0, endCenter: c, endRadius: size / 2, options: [])
        return ctx.makeImage()!
    }

    /// A raindrop's streak.
    static let streak: CGImage = {
        let width: CGFloat = 4, height: CGFloat = 40
        let ctx = CGContext(
            data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let fall = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [NSColor.white.cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
                              locations: [0, 1])!
        ctx.clip(to: CGRect(x: 1.4, y: 0, width: 1.2, height: height))
        ctx.drawLinearGradient(fall, start: CGPoint(x: 2, y: 0), end: CGPoint(x: 2, y: height), options: [])
        return ctx.makeImage()!
    }()

    /// Crackle: sparks spitting out every way, gone in a blink.
    static func crackle(rate: Float, velocity: CGFloat, lifetime: Float, scale: CGFloat) -> [CAEmitterCell] {
        [(flash, Float(1)), (volt, Float(0.8)), (plasma, Float(0.4)), (bolt, Float(0.3))].map { colour, share in
            let cell = Arcane.cell(spark, colour: colour, birthRate: rate * share, lifetime: lifetime,
                                   velocity: velocity, scale: scale)
            cell.emissionRange = .pi * 2
            cell.yAcceleration = -velocity * 0.6
            cell.spin = 6
            cell.spinRange = 12
            cell.scaleSpeed = -scale * 0.8
            return cell
        }
    }

    /// Rain: streaks driven down and a little sideways.
    static func rain(rate: Float, velocity: CGFloat, lifetime: Float, scale: CGFloat) -> [CAEmitterCell] {
        [(flash, Float(1)), (volt, Float(0.6))].map { colour, share in
            let cell = Arcane.cell(streak, colour: colour.withAlphaComponent(0.55), birthRate: rate * share,
                                   lifetime: lifetime, velocity: velocity, scale: scale)
            cell.emissionLongitude = -.pi / 2 - 0.12
            cell.emissionRange = 0.02
            cell.velocityRange = velocity * 0.2
            cell.yAcceleration = -velocity * 0.5
            cell.xAcceleration = 0
            cell.spin = 0
            cell.spinRange = 0
            cell.scaleRange = scale * 0.3
            cell.scaleSpeed = 0
            cell.alphaSpeed = 0
            return cell
        }
    }

    /// Two layers for a bolt: a wide glow and a hot core.
    static func boltLayers(in bounds: CGRect, glow: CGFloat = 12, core: CGFloat = 2.2) -> (glow: CAShapeLayer, core: CAShapeLayer) {
        let halo = CAShapeLayer()
        let hot = CAShapeLayer()
        for (shape, width, colour) in [(halo, glow, volt.withAlphaComponent(0.35)), (hot, core, NSColor.white)] {
            shape.frame = bounds
            shape.fillColor = nil
            shape.strokeColor = colour.cgColor
            shape.lineWidth = width
            shape.lineJoin = .bevel
            shape.lineCap = .round
            shape.opacity = 0
        }
        hot.shadowColor = flash.cgColor
        hot.shadowRadius = 6
        hot.shadowOpacity = 1
        hot.shadowOffset = .zero
        return (halo, hot)
    }
}

// MARK: - live current

/// Live current round an outline: a plasma haze, a blue glow and a white-hot
/// core twitching through a dozen shapes, and a fainter second strand out of
/// step with it, so the pattern never visibly repeats. All of it plays on the
/// render server; nothing here wakes the app.
final class ElectricRim {
    let layer = CALayer()
    private let haze = CAShapeLayer()
    private let glow = CAShapeLayer()
    private let core = CAShapeLayer()
    private let strand = CAShapeLayer()
    private var shaped: (CGRect, Int)?
    private(set) var points: [CGPoint] = []
    private(set) var live = false
    private var frames: (main: [CGPath], strand: [CGPath]) = ([], [])
    var amplitude: CGFloat
    /// Seconds each shape is held.
    var interval: CFTimeInterval = 1.0 / 14

    init(amplitude: CGFloat = 3, core width: CGFloat = 1.2, colour: NSColor = Tempest.volt) {
        self.amplitude = amplitude
        for (shape, lineWidth, stroke) in [
            (haze, width * 6, Tempest.plasma.withAlphaComponent(0.16)),
            (glow, width * 2.8, colour.withAlphaComponent(0.55)),
            (strand, width * 0.8, colour.withAlphaComponent(0.7)),
            (core, width, Tempest.flash),
        ] {
            shape.fillColor = nil
            shape.strokeColor = stroke.cgColor
            shape.lineWidth = lineWidth
            shape.lineJoin = .miter
            shape.miterLimit = 3
            shape.lineCap = .round
            layer.addSublayer(shape)
        }
        layer.opacity = 0
    }

    /// Follow `path`; regenerates the shapes only when it really changed.
    func fit(path: CGPath, bounds: CGRect, seed: Int = 1) {
        let outline = Tempest.outline(of: path)
        let key = (path.boundingBox, outline.points.count)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer.frame = bounds
        for shape in [haze, glow, core, strand] { shape.frame = layer.bounds }
        if let shaped, shaped.0 == key.0, shaped.1 == key.1 { return }
        shaped = key
        points = outline.points
        frames.main = (0..<12).map {
            Tempest.twitch(outline.points, closed: outline.closed, seed: seed &* 101 &+ $0, amplitude: amplitude)
        }
        frames.strand = (0..<11).map {
            Tempest.twitch(outline.points, closed: outline.closed, seed: seed &* 211 &+ $0 &+ 50,
                           amplitude: amplitude * 1.5, spurs: 1)
        }
        for shape in [haze, glow, core] { shape.path = frames.main[0] }
        strand.path = frames.strand[0]
        if live { animate() }
    }

    /// Crackling, forever (until `stop`).
    func start() {
        live = true
        layer.opacity = 1
        animate()
    }

    func stop(fade: CFTimeInterval = 0) {
        live = false
        if fade > 0 {
            let out = CABasicAnimation(keyPath: "opacity")
            out.fromValue = layer.presentation()?.opacity ?? layer.opacity
            out.toValue = 0
            out.duration = fade
            layer.add(out, forKey: "fade")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = 0
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + fade + 0.05) { [weak self] in
            guard let self, !self.live else { return }
            for shape in [self.haze, self.glow, self.core, self.strand] { shape.removeAllAnimations() }
        }
    }

    private func animate() {
        guard !frames.main.isEmpty, !Motion.reduced else { return }
        let main = Tempest.twitching(frames.main, every: interval)
        for shape in [haze, glow, core] { shape.add(main, forKey: "twitch") }
        strand.add(Tempest.twitching(frames.strand, every: interval * 1.27), forKey: "twitch")
        core.add(Tempest.stutter([1, 0.75, 1, 1, 0.45, 1, 0.9, 1, 1, 0.6, 1], duration: 1.1), forKey: "stutter")
        strand.add(Tempest.stutter([0.7, 0, 0.5, 0.9, 0, 0, 0.6, 0.3, 0.8], duration: 0.97), forKey: "stutter")
    }
}

// MARK: - menus

/// Over a Tempest menu: a border of live current twitching round the whole
/// outline, the corners lit like electrodes; every second or two an arc
/// leaps across a corner with a spit of sparks; now and then sheet lightning
/// flares inside, behind the content; rain runs down behind it; a charged
/// glow lines the inside of the edge; and a flash as it opens.
final class TempestChromeView: NSView, ThemeChrome {
    private let inner = CAShapeLayer()
    private let innerMask = CAShapeLayer()
    private let sheet = CAGradientLayer()
    private let rain = CAEmitterLayer()
    private let flashLayer = CALayer()
    private let current = ElectricRim(amplitude: 2.6)
    private let leapGlow: CAShapeLayer
    private let leapCore: CAShapeLayer
    private let crackle = CAEmitterLayer()
    private let ends = CAEmitterLayer()
    private var nodes: [CALayer] = []
    private var generation = 0
    private var seed = Int.random(in: 0..<10_000)
    private var lastSize: CGSize = .zero

    override init(frame: NSRect) {
        let bolt = Tempest.boltLayers(in: .zero, glow: 7, core: 1.3)
        leapGlow = bolt.glow
        leapCore = bolt.core
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true

        // a charged glow just inside the edge, baked
        inner.fillColor = nil
        inner.strokeColor = Tempest.volt.withAlphaComponent(0.16).cgColor
        inner.lineWidth = 22
        inner.mask = innerMask
        layer?.addSublayer(inner)

        // sheet lightning, somewhere behind the content
        sheet.type = .radial
        sheet.colors = [Tempest.flash.withAlphaComponent(0.32).cgColor, Tempest.plasma.withAlphaComponent(0.14).cgColor,
                        NSColor.clear.cgColor]
        sheet.locations = [0, 0.45, 1]
        sheet.startPoint = CGPoint(x: 0.5, y: 0.5)
        sheet.endPoint = CGPoint(x: 1, y: 1)
        sheet.opacity = 0
        layer?.addSublayer(sheet)

        rain.emitterShape = .line
        rain.renderMode = .additive
        let drops = Tempest.rain(rate: 22, velocity: 300, lifetime: 1.3, scale: 0.42)
        for cell in drops { cell.color = Tempest.volt.withAlphaComponent(0.2).cgColor }
        rain.emitterCells = drops
        layer?.addSublayer(rain)

        flashLayer.backgroundColor = Tempest.flash.cgColor
        flashLayer.opacity = 0
        layer?.addSublayer(flashLayer)

        crackle.emitterShape = .rectangle
        crackle.emitterMode = .outline
        crackle.renderMode = .additive
        crackle.birthRate = 0
        crackle.emitterCells = Tempest.crackle(rate: 70, velocity: 70, lifetime: 0.35, scale: 0.3)
        layer?.addSublayer(crackle)

        layer?.addSublayer(current.layer)
        layer?.addSublayer(leapGlow)
        layer?.addSublayer(leapCore)

        ends.emitterShape = .line
        ends.renderMode = .additive
        ends.birthRate = 0
        ends.emitterCells = Tempest.crackle(rate: 160, velocity: 70, lifetime: 0.3, scale: 0.28)
        layer?.addSublayer(ends)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func fit(size: NSSize, style: PanelStyle?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let bounds = CGRect(origin: .zero, size: size)
        func outline(_ inset: CGFloat) -> CGPath {
            let rect = bounds.insetBy(dx: inset, dy: inset)
            return style.map { PanelGeometry.path(in: rect, style: $0) }
                ?? CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        }
        let edge = outline(0.6)
        inner.frame = bounds
        innerMask.frame = bounds
        if size != lastSize {
            inner.path = edge
            innerMask.path = edge
            inner.shouldRasterize = true
            inner.rasterizationScale = NSScreen.main?.backingScaleFactor ?? 2
        }
        // the current stays clear of the clipped edge
        current.fit(path: outline(current.amplitude * 1.4 + 1), bounds: bounds, seed: seed)
        leapGlow.frame = bounds
        leapCore.frame = bounds
        ends.frame = bounds
        rain.frame = bounds
        rain.emitterPosition = CGPoint(x: size.width / 2 + 20, y: size.height + 30)
        rain.emitterSize = CGSize(width: size.width * 1.2, height: 1)
        flashLayer.frame = bounds
        crackle.frame = bounds
        crackle.emitterPosition = CGPoint(x: size.width / 2, y: size.height / 2)
        crackle.emitterSize = size
        sheet.bounds = CGRect(x: 0, y: 0, width: size.width * 1.3, height: size.height * 1.3)
        if size != lastSize { placeNodes(edge) }
        lastSize = size
    }

    /// Electrodes at the outline's sharp corners: hard white points that
    /// stutter with the current.
    private func placeNodes(_ edge: CGPath) {
        nodes.forEach { $0.removeFromSuperlayer() }
        nodes = []
        var corners: [CGPoint] = []
        edge.applyWithBlock { element in
            let e = element.pointee
            if e.type == .addLineToPoint || e.type == .moveToPoint { corners.append(e.points[0]) }
        }
        guard corners.count > 3 else { return }
        var picked: [CGPoint] = []
        for i in 0..<corners.count {
            let a = corners[(i - 1 + corners.count) % corners.count], p = corners[i], b = corners[(i + 1) % corners.count]
            let turn = abs(atan2(b.y - p.y, b.x - p.x) - atan2(p.y - a.y, p.x - a.x))
            let bend = min(turn, 2 * .pi - turn)
            if bend > 0.5, !picked.contains(where: { hypot($0.x - p.x, $0.y - p.y) < 14 }) { picked.append(p) }
        }
        for (i, p) in picked.prefix(10).enumerated() {
            let node = CALayer()
            node.contents = Tempest.node
            node.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
            node.position = p
            node.compositingFilter = "screenBlendMode"
            node.opacity = 0
            layer?.addSublayer(node)
            nodes.append(node)
            if current.live { light(node, index: i) }
        }
    }

    private func light(_ node: CALayer, index: Int) {
        node.opacity = 0.9
        guard !Motion.reduced else { return }
        let levels: [Float] = [[1, 0.5, 1, 1, 0.2, 0.9, 1], [0.8, 1, 0.3, 1, 1, 0.6], [1, 1, 0.4, 0.8, 1, 0.1, 1, 0.7]][index % 3]
        node.add(Tempest.stutter(levels, duration: 0.6 + Double(index % 4) * 0.13), forKey: "stutter")
    }

    func powerOn() {
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.values = [0.55, 0, 0.3, 0, 0.12, 0]
        flash.keyTimes = [0, 0.2, 0.32, 0.5, 0.6, 1]
        flash.duration = 0.5
        flashLayer.add(flash, forKey: "flash")
        current.start()
        for (i, node) in nodes.enumerated() { light(node, index: i) }
        Arcane.burst(crackle, strength: 1, for: 0.1)
        generation += 1
        guard !Motion.reduced else { return }
        leaps(generation, after: 0.35)
        sheets(generation, after: 1.2 + Double.random(in: 0...1.5))
    }

    func powerOff() {
        generation += 1
        leap(strength: 1.4)
        current.stop(fade: 0.3)
        for node in nodes { node.removeAllAnimations(); node.opacity = 0 }
    }

    /// Arcs leaping across a corner, at uneven times, while open.
    private func leaps(_ gen: Int, after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.generation == gen, self.window != nil else { return }
            self.leap(strength: 1)
            // sometimes a second straight after, the way real arcs go
            if Double.random(in: 0...1) < 0.3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                    guard let self, self.generation == gen else { return }
                    self.leap(strength: 0.7)
                }
            }
            self.leaps(gen, after: Double.random(in: 0.9...2.6))
        }
    }

    private func leap(strength: Float) {
        seed += 1
        guard let arc = Tempest.leap(current.points, seed: seed) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        leapGlow.path = arc.path
        leapCore.path = arc.path
        let (a, b) = arc.ends
        ends.emitterPosition = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        ends.emitterSize = CGSize(width: hypot(b.x - a.x, b.y - a.y), height: 1)
        CATransaction.commit()
        let flicker = CAKeyframeAnimation(keyPath: "opacity")
        flicker.values = [0, 1, 0.15, 1, 0.5, 0.9, 0]
        flicker.keyTimes = [0, 0.08, 0.2, 0.3, 0.5, 0.65, 1]
        flicker.calculationMode = .discrete
        flicker.duration = 0.34
        leapGlow.add(flicker, forKey: "flicker")
        leapCore.add(flicker, forKey: "flicker")
        Arcane.burst(ends, strength: strength, for: 0.06)
    }

    /// Sheet lightning flaring somewhere inside, now and then.
    private func sheets(_ gen: Int, after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.generation == gen, self.window != nil else { return }
            let size = self.bounds.size
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.sheet.position = CGPoint(x: size.width * .random(in: 0.15...0.85), y: size.height * .random(in: 0.3...0.95))
            CATransaction.commit()
            let flare = CAKeyframeAnimation(keyPath: "opacity")
            flare.values = [0, 1, 0.2, 0.8, 0.1, 0]
            flare.keyTimes = [0, 0.06, 0.16, 0.26, 0.5, 1]
            flare.duration = 0.9
            self.sheet.add(flare, forKey: "flare")
            self.sheets(gen, after: Double.random(in: 3.5...8))
        }
    }
}

// MARK: - the frame

/// Over the frame, per display: a rim humming with charge, baked and still;
/// behind the windows, rain streaking down the sides and a sky that can
/// flash. When the storm stirs, the whole rim surges into live current for a
/// few seconds — twitching, arcs leaping off it — while a forked bolt comes
/// down the sky behind the windows and lights it up twice. Then it rests.
final class TempestFramePanel: FrameOverlayPanel {
    private var recurring: [Recurring] = []
    private var strikes = 0

    init(screen: NSScreen, inset: CGFloat, radius: CGFloat) {
        super.init(screen: screen)

        let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        root.wantsLayer = true
        contentView = root
        let bounds = root.bounds
        let opening = bounds.insetBy(dx: inset, dy: inset)
        let path = CGPath(roundedRect: opening, cornerWidth: radius, cornerHeight: radius, transform: nil)

        let edge = CAShapeLayer()
        edge.frame = bounds
        edge.path = path
        edge.fillColor = nil
        edge.strokeColor = Tempest.volt.withAlphaComponent(0.7).cgColor
        edge.lineWidth = 1.4
        edge.shadowColor = Tempest.volt.cgColor
        edge.shadowRadius = 12
        edge.shadowOpacity = 1
        edge.shadowOffset = .zero
        edge.bakeGlow(shape: path, width: 1.4)
        root.layer?.addSublayer(edge)

        let current = ElectricRim(amplitude: 3.2, core: 1.4)
        current.fit(path: path, bounds: bounds, seed: Int(bounds.width))
        root.layer?.addSublayer(current.layer)

        let leap = Tempest.boltLayers(in: bounds, glow: 9, core: 1.6)
        root.layer?.addSublayer(leap.glow)
        root.layer?.addSublayer(leap.core)
        let sparks = CAEmitterLayer()
        sparks.frame = bounds
        sparks.emitterShape = .point
        sparks.renderMode = .additive
        sparks.birthRate = 0
        sparks.emitterCells = Tempest.crackle(rate: 260, velocity: 110, lifetime: 0.4, scale: 0.3)
        root.layer?.addSublayer(sparks)

        // the sky behind the windows, ready to flash
        let sky = CAGradientLayer()
        sky.frame = bounds
        sky.colors = [Tempest.flash.withAlphaComponent(0.26).cgColor, Tempest.plasma.withAlphaComponent(0.12).cgColor,
                      Tempest.volt.withAlphaComponent(0.05).cgColor, NSColor.clear.cgColor]
        sky.locations = [0, 0.3, 0.6, 1]
        sky.startPoint = CGPoint(x: 0.5, y: 1)
        sky.endPoint = CGPoint(x: 0.5, y: 0)
        sky.opacity = 0
        backdrop.root.layer?.addSublayer(sky)

        // and a fork of lightning down it
        let fork = Tempest.boltLayers(in: bounds, glow: 22, core: 3)
        backdrop.root.layer?.addSublayer(fork.glow)
        backdrop.root.layer?.addSublayer(fork.core)

        for x in [opening.minX, opening.maxX] {
            let side = CAEmitterLayer()
            let strip: CGFloat = 140
            side.frame = CGRect(x: x - strip / 2, y: 0, width: strip, height: bounds.height)
            side.masksToBounds = true
            side.emitterShape = .line
            side.emitterPosition = CGPoint(x: strip / 2 + 30, y: bounds.height + 20)
            side.emitterSize = CGSize(width: strip, height: 1)
            side.renderMode = .additive
            side.emitterCells = Tempest.rain(rate: 14, velocity: 460, lifetime: 2.6, scale: 0.5)
            backdrop.root.layer?.addSublayer(side)
            recurring.append(side.gusting(every: Tempest.gustPeriod, for: 5))
        }

        func flicker(_ values: [Float], _ times: [NSNumber], _ duration: CFTimeInterval, discrete: Bool = true) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = values
            a.keyTimes = times
            a.duration = duration
            if discrete { a.calculationMode = .discrete }
            return a
        }

        let period = Tempest.gustPeriod
        recurring.append(Recurring(every: period, after: Recurring.untilNext(period) + 0.6) { [weak self, weak sky] in
            guard let self, !Motion.reduced else { return }
            self.strikes += 1
            let seed = self.strikes * 7 + Int(bounds.width)
            var dice = Tempest.Dice(seed)

            // the rim surges
            current.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { current.stop(fade: 0.5) }

            // arcs leap off it, three of them
            for k in 0..<3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15 + Double(k) * 0.7) {
                    guard let arc = Tempest.leap(current.points, seed: seed &* 3 &+ k) else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    leap.glow.path = arc.path
                    leap.core.path = arc.path
                    sparks.emitterPosition = arc.ends.1
                    CATransaction.commit()
                    let f = flicker([0, 1, 0.2, 1, 0.4, 0], [0, 0.1, 0.25, 0.4, 0.6, 1], 0.4)
                    leap.glow.add(f, forKey: "flicker")
                    leap.core.add(f, forKey: "flicker")
                    Arcane.burst(sparks, strength: 1, for: 0.06)
                }
            }

            // the fork comes down the sky
            let x = bounds.width * (0.12 + 0.76 * dice.next())
            let top = CGPoint(x: x + (dice.next() - 0.5) * 120, y: bounds.height + 10)
            let ground = CGPoint(x: x, y: bounds.height * (0.25 + 0.35 * dice.next()))
            let bolt = Tempest.lightning(from: top, to: ground, seed: seed, forks: 5)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fork.glow.path = bolt
            fork.core.path = bolt
            CATransaction.commit()
            let strike = flicker([0, 1, 0.1, 1, 0.5, 0], [0, 0.04, 0.12, 0.2, 0.42, 1], 0.9, discrete: false)
            fork.glow.add(strike, forKey: "strike")
            fork.core.add(strike, forKey: "strike")
            sky?.add(flicker([0, 1, 0.1, 0.8, 0], [0, 0.05, 0.15, 0.25, 1], 1.6, discrete: false), forKey: "flash")
        })
    }
}

// MARK: - the bar

/// Current along the bar's foot: a hairline that hums; when the storm stirs,
/// the whole length surges into live current for a moment, a white-hot
/// pulse racing end to end along it and sparks spitting where it lands.
struct TempestBarTrim: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { TempestBarTrimView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class TempestBarTrimView: NSView {
    private let base = CAGradientLayer()
    private let current = ElectricRim(amplitude: 2.4, core: 1)
    private let runner = CALayer()
    private let sparks = CAEmitterLayer()
    private var recurring: [Recurring] = []
    private var seed = 3

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        base.colors = [Tempest.plasma.withAlphaComponent(0).cgColor, Tempest.volt.withAlphaComponent(0.85).cgColor,
                       Tempest.flash.withAlphaComponent(0.8).cgColor, Tempest.volt.withAlphaComponent(0.85).cgColor,
                       Tempest.plasma.withAlphaComponent(0).cgColor]
        base.locations = [0, 0.18, 0.5, 0.82, 1]
        base.startPoint = CGPoint(x: 0, y: 0.5)
        base.endPoint = CGPoint(x: 1, y: 0.5)
        base.shadowColor = Tempest.volt.cgColor
        base.shadowRadius = 5
        base.shadowOpacity = 1
        base.shadowOffset = .zero
        layer?.addSublayer(base)

        layer?.addSublayer(current.layer)

        runner.contents = Tempest.node
        runner.bounds = CGRect(x: 0, y: 0, width: 26, height: 26)
        runner.compositingFilter = "screenBlendMode"
        runner.opacity = 0
        layer?.addSublayer(runner)

        sparks.emitterShape = .point
        sparks.renderMode = .additive
        sparks.birthRate = 0
        sparks.emitterCells = Tempest.crackle(rate: 90, velocity: 50, lifetime: 0.35, scale: 0.24)
        layer?.addSublayer(sparks)

        let period = Tempest.gustPeriod
        recurring = [Recurring(every: period, after: Recurring.untilNext(period) + 0.7) { [weak self] in self?.surge() }]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1.2)
        base.shadowPath = CGPath(rect: base.bounds, transform: nil)
        let line = CGMutablePath()
        line.move(to: CGPoint(x: bounds.width * 0.03, y: 3))
        line.addLine(to: CGPoint(x: bounds.width * 0.97, y: 3))
        current.fit(path: line, bounds: bounds, seed: Int(bounds.width))
        sparks.frame = bounds
        CATransaction.commit()
    }

    private func surge() {
        guard !Motion.reduced, bounds.width > 40 else { return }
        seed += 1
        var dice = Tempest.Dice(seed)
        let leftward = dice.next() > 0.5
        let from = CGPoint(x: bounds.width * (leftward ? 0.97 : 0.03), y: 3)
        let to = CGPoint(x: bounds.width * (leftward ? 0.03 : 0.97), y: 3)
        current.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.current.stop(fade: 0.35) }

        let race = CAKeyframeAnimation(keyPath: "position")
        race.values = [from, to].map { NSValue(point: $0) }
        race.duration = 0.75
        race.timingFunction = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.9, 0.6)
        let glow = CAKeyframeAnimation(keyPath: "opacity")
        glow.values = [0, 1, 0.6, 1, 1, 0]
        glow.keyTimes = [0, 0.05, 0.4, 0.5, 0.95, 1]
        glow.duration = 0.75
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        runner.position = to
        sparks.emitterPosition = from
        CATransaction.commit()
        runner.add(race, forKey: "race")
        runner.add(glow, forKey: "glow")
        Arcane.burst(sparks, strength: 0.6, for: 0.08)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.72) { [weak self] in
            guard let self else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.sparks.emitterPosition = to
            CATransaction.commit()
            Arcane.burst(self.sparks, strength: 1.4, for: 0.12)
        }
    }
}

// MARK: - the storm breaking

/// Switching to Tempest: the light drops, a downpour sweeps in, and a volley
/// of bolts strikes — the last the greatest, down the middle — each with a
/// flash across the whole display, a shockwave ringing out and a shower of
/// sparks where it lands, its afterimage burning violet for a moment — then
/// the storm passes on.
enum TempestStrike {
    private static var panels: [NSPanel] = []

    static func play() {
        guard panels.isEmpty, !Motion.reduced else { return }
        panels = NSScreen.screens.enumerated().map { index, screen in
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.level = WindowLevel.overlay
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            root.wantsLayer = true
            let bounds = root.bounds

            let dark = CAGradientLayer()
            dark.frame = bounds
            dark.colors = [Tempest.slate.withAlphaComponent(0.8).cgColor, Tempest.plasma.withAlphaComponent(0.12).cgColor,
                          Tempest.slate.withAlphaComponent(0.5).cgColor]
            dark.startPoint = CGPoint(x: 0.5, y: 1)
            dark.endPoint = CGPoint(x: 0.5, y: 0)
            dark.opacity = 0
            root.layer?.addSublayer(dark)

            let rain = CAEmitterLayer()
            rain.frame = bounds
            rain.emitterShape = .line
            rain.emitterPosition = CGPoint(x: bounds.midX + 80, y: bounds.height + 40)
            rain.emitterSize = CGSize(width: bounds.width * 1.2, height: 1)
            rain.renderMode = .additive
            rain.birthRate = 0
            rain.emitterCells = Tempest.rain(rate: 600, velocity: 1100, lifetime: 1.2, scale: 0.7)
            root.layer?.addSublayer(rain)

            let flash = CALayer()
            flash.frame = bounds
            flash.backgroundColor = Tempest.flash.cgColor
            flash.opacity = 0
            root.layer?.addSublayer(flash)

            var bolts: [(CAShapeLayer, CAShapeLayer, CAShapeLayer, CAShapeLayer, CAEmitterLayer, Double, CGFloat)] = []
            let volley: [(x: CGFloat, at: Double, size: CGFloat)] = [(0.22, 0.45, 0.75), (0.78, 0.85, 0.8), (0.4, 1.15, 0.6),
                                                                      (0.55, 1.6, 1.3)]
            for (i, strike) in volley.enumerated() {
                let top = CGPoint(x: bounds.width * strike.x + 70, y: bounds.height + 10)
                let ground = CGPoint(x: bounds.width * strike.x - 50,
                                     y: bounds.height * (strike.size > 1 ? 0.06 : 0.14 + 0.1 * CGFloat(i % 2)))
                let layers = Tempest.boltLayers(in: bounds, glow: 26 * strike.size, core: 4 * strike.size)
                let path = Tempest.lightning(from: top, to: ground, seed: 11 + i * 17 + index * 5,
                                             forks: strike.size > 1 ? 8 : 4)
                // the afterimage: the bolt's shape burnt violet into the eye
                let after = CAShapeLayer()
                after.frame = bounds
                after.path = path
                after.fillColor = nil
                after.strokeColor = Tempest.plasma.withAlphaComponent(0.7).cgColor
                after.lineWidth = 6 * strike.size
                after.lineJoin = .bevel
                after.opacity = 0
                root.layer?.addSublayer(after)
                layers.glow.path = path
                layers.core.path = path
                root.layer?.addSublayer(layers.glow)
                root.layer?.addSublayer(layers.core)
                // the shockwave where it lands
                let ring = CAShapeLayer()
                let r: CGFloat = 60 * strike.size
                ring.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
                ring.position = ground
                ring.path = CGPath(ellipseIn: ring.bounds.insetBy(dx: 2, dy: 2), transform: nil)
                ring.fillColor = nil
                ring.strokeColor = Tempest.flash.cgColor
                ring.lineWidth = 3
                ring.shadowColor = Tempest.volt.cgColor
                ring.shadowRadius = 10
                ring.shadowOpacity = 1
                ring.shadowOffset = .zero
                ring.opacity = 0
                root.layer?.addSublayer(ring)
                let impact = CAEmitterLayer()
                impact.frame = bounds
                impact.emitterShape = .point
                impact.emitterPosition = ground
                impact.renderMode = .additive
                impact.birthRate = 0
                impact.emitterCells = Tempest.crackle(rate: 400 * Float(strike.size), velocity: 320 * strike.size,
                                                      lifetime: 0.6, scale: 0.5)
                root.layer?.addSublayer(impact)
                bolts.append((layers.glow, layers.core, after, ring, impact, strike.at, strike.size))
            }

            panel.contentView = root
            panel.orderFrontRegardless()

            func animate(_ layer: CALayer, _ key: String, values: [Any], times: [NSNumber], duration: Double,
                         begin: Double = 0, discrete: Bool = false) {
                let a = CAKeyframeAnimation(keyPath: key)
                a.values = values
                a.keyTimes = times
                a.duration = duration
                a.beginTime = CACurrentMediaTime() + begin
                a.fillMode = .both
                a.isRemovedOnCompletion = false
                if discrete { a.calculationMode = .discrete }
                layer.add(a, forKey: key)
            }
            let total = 3.8
            animate(dark, "opacity", values: [0, 1, 1, 0], times: [0, 0.1, 0.74, 1], duration: total)
            Arcane.burst(rain, strength: 1, for: 2.8)
            for (glow, core, after, ring, impact, at, size) in bolts {
                for layer in [glow, core] {
                    animate(layer, "opacity", values: [0, 1, 0.15, 1, 0.5, 0], times: [0, 0.04, 0.12, 0.2, 0.4, 1],
                            duration: 0.9, begin: at, discrete: false)
                }
                animate(after, "opacity", values: [0, 0, 0.8, 0], times: [0, 0.15, 0.3, 1], duration: 1.6, begin: at)
                animate(ring, "opacity", values: [0, 1, 0], times: [0, 0.08, 1], duration: 0.7, begin: at + 0.03)
                animate(ring, "transform.scale", values: [0.2, 1, 2.6], times: [0, 0.25, 1], duration: 0.7, begin: at + 0.03)
                animate(flash, "opacity", values: [0, min(0.85, 0.75 * size), 0.05, min(0.6, 0.5 * size), 0], times: [0, 0.05, 0.18, 0.3, 1],
                        duration: 0.7, begin: at)
                DispatchQueue.main.asyncAfter(deadline: .now() + at + 0.03) {
                    Arcane.burst(impact, strength: 1, for: 0.1)
                }
            }
            return panel
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            for panel in panels { panel.orderOut(nil) }
            panels.removeAll()
        }
    }
}

// MARK: - SwiftUI pieces

/// A lightning bolt glyph: the zigzag of a strike.
struct BoltShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path()
        path.addLines([p(0.62, 0), p(0.18, 0.56), p(0.46, 0.56), p(0.34, 1), p(0.84, 0.4), p(0.54, 0.4), p(0.7, 0)])
        path.closeSubpath()
        return path
    }
}

/// A diamond.
struct DiamondShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.midY),
                       CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.midY)])
        path.closeSubpath()
        return path
    }
}

/// Strokes a run of current three times over: plasma haze, coloured glow,
/// white-hot core.
private func electrify(_ ctx: GraphicsContext, _ path: Path, colour: Color, core: CGFloat = 1) {
    ctx.stroke(path, with: .color(Color(nsColor: Tempest.plasma).opacity(0.22)), style: StrokeStyle(lineWidth: core * 6, lineCap: .round, lineJoin: .round))
    ctx.stroke(path, with: .color(colour.opacity(0.65)), style: StrokeStyle(lineWidth: core * 2.6, lineCap: .round, lineJoin: .miter))
    ctx.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: core, lineCap: .round, lineJoin: .miter))
}

/// The frame rate of live current in the kit; nothing while motion is reduced.
private func crackleRate(_ live: Bool, _ every: Double = 0.075) -> Double { live && !Motion.reduced ? every : 3600 }

/// A border of live current twitching round `shape`: the same current as a
/// Tempest panel's rim, at the scale of a row or a switch.
struct LiveBorder<S: Shape>: View {
    let shape: S
    let colour: Color
    var live = true
    var amplitude: CGFloat = 2.2
    var core: CGFloat = 0.9

    var body: some View {
        TimelineView(.periodic(from: .now, by: crackleRate(live))) { context in
            let seed = Int(context.date.timeIntervalSinceReferenceDate * 13)
            Canvas { ctx, size in
                let rect = CGRect(origin: .zero, size: size).insetBy(dx: amplitude, dy: amplitude)
                let outline = Tempest.outline(of: shape.path(in: rect).cgPath, step: 5)
                let path = Path(Tempest.twitch(outline.points, closed: outline.closed, seed: seed,
                                               amplitude: amplitude, spurs: seed % 3 == 0 ? 1 : 0))
                electrify(ctx, path, colour: colour, core: core)
            }
            // now and then the current browns out for a tick
            .opacity(seed % 17 == 0 ? 0.35 : 1)
        }
        .allowsHitTesting(false)
    }
}

/// A line of current across its rectangle — two strands, the second out of
/// step — redrawn every few frames while `live`.
struct CurrentLine: View {
    let colour: Color
    var live = true
    var roughness: CGFloat = 0.06

    var body: some View {
        TimelineView(.periodic(from: .now, by: crackleRate(live, 0.08))) { context in
            let seed = Int(context.date.timeIntervalSinceReferenceDate * 12)
            Canvas { ctx, size in
                func strand(_ seed: Int, _ roughness: CGFloat) -> Path {
                    var dice = Tempest.Dice(seed)
                    let points = Tempest.jag(from: CGPoint(x: 0, y: size.height / 2), to: CGPoint(x: size.width, y: size.height / 2),
                                             roughness: roughness, depth: 5, dice: &dice)
                    var path = Path()
                    path.addLines(points.map { CGPoint(x: $0.x, y: max(0, min(size.height, $0.y))) })
                    return path
                }
                if live, seed % 2 == 0 {
                    ctx.stroke(strand(seed &* 7 &+ 3, roughness * 1.6), with: .color(colour.opacity(0.55)), lineWidth: 0.7)
                }
                electrify(ctx, strand(seed, roughness), colour: colour, core: 0.9)
            }
            .opacity(live && seed % 23 == 0 ? 0.3 : 1)
        }
        .allowsHitTesting(false)
    }
}

/// A ring of current: two jagged circles out of step, sparks riding round
/// it, redrawn while live.
struct CrackleRing: View {
    let colour: Color
    var live = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: crackleRate(live, 0.085))) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let seed = Int(time * 12)
            Canvas { ctx, size in
                let r = min(size.width, size.height) / 2 - 4
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                func ring(_ seed: Int, _ wobble: CGFloat) -> Path {
                    var dice = Tempest.Dice(seed)
                    var path = Path()
                    let count = 40
                    for i in 0...count {
                        let a = CGFloat(i % count) / CGFloat(count) * 2 * .pi
                        let rr = i == count ? r : r + (dice.next() - 0.5) * wobble
                        let p = CGPoint(x: c.x + rr * cos(a), y: c.y + rr * sin(a))
                        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    return path
                }
                ctx.stroke(ring(seed &+ 77, 9), with: .color(colour.opacity(0.4)), lineWidth: 0.7)
                electrify(ctx, ring(seed, 5), colour: colour, core: 0.9)
                // sparks riding round it
                for k in 0..<3 {
                    let a = CGFloat(time) * (k == 1 ? -2.6 : 1.9) + CGFloat(k) * 2.1
                    let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)),
                             with: .color(colour.opacity(0.35)))
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.6, y: p.y - 1.6, width: 3.2, height: 3.2)), with: .color(.white))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Rain running down its parent, slanted.
struct RainStreaks: View {
    let colour: Color
    var count = 10

    var body: some View {
        GeometryReader { geo in
            ForEach(0..<count, id: \.self) { index in
                RainDrop(colour: colour, delay: Double(index) * 0.13, travel: geo.size.height,
                         length: CGFloat(8 + (index * 5) % 10))
                    .position(x: geo.size.width * CGFloat((index * 37 + 5) % 100) / 100, y: 0)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct RainDrop: View {
    let colour: Color
    let delay: Double
    let travel: CGFloat
    let length: CGFloat

    @State private var fallen = false

    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: [colour.opacity(0), colour], startPoint: .top, endPoint: .bottom))
            .frame(width: 1, height: length)
            .rotationEffect(.degrees(12))
            .offset(x: fallen ? -travel * 0.2 : 0, y: fallen ? travel + length : -length)
            .onAppear {
                guard !Motion.reduced else { return }
                withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false).delay(delay)) { fallen = true }
            }
    }
}

/// Lettering live with current: it surges white now and then, and when the
/// circuit fails for a tick it splits into blue and violet ghosts either side.
struct FlickeringText: View {
    let text: String
    let font: Font
    let colours: [Color]
    let glow: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: Motion.reduced ? 3600 : 0.08)) { context in
            let tick = Int(context.date.timeIntervalSinceReferenceDate * 12.5)
            // dark for a tick or two in every few seconds, at uneven times
            let dark = tick % 37 == 0 || tick % 37 == 2 || tick % 53 == 0
            let surge = tick % 41 == 5 || tick % 41 == 6
            let split: CGFloat = dark ? 2 : (tick % 41 == 7 ? 1 : 0)
            ZStack {
                if split > 0 {
                    Text(text).font(font).foregroundColor(glow).offset(x: -split, y: 0.5).opacity(0.75)
                    Text(text).font(font).foregroundColor(Color(nsColor: Tempest.plasma)).offset(x: split, y: -0.5).opacity(0.75)
                }
                Text(text)
                    .font(font)
                    .foregroundStyle(LinearGradient(colors: surge ? [.white, .white] : colours,
                                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: glow.opacity(dark ? 0.1 : 0.9), radius: dark ? 2 : (surge ? 12 : 7))
                    .shadow(color: Color(nsColor: Tempest.plasma).opacity(surge ? 0.8 : 0.35), radius: surge ? 18 : 10)
                    .opacity(dark ? 0.55 : 1)
            }
        }
    }
}

/// Sheet lightning: a flare of light somewhere in its rectangle, now and
/// then, flickering.
struct SheetLightning: View {
    let colour: Color
    var every = 43

    var body: some View {
        TimelineView(.periodic(from: .now, by: Motion.reduced ? 3600 : 0.08)) { context in
            let tick = Int(context.date.timeIntervalSinceReferenceDate * 12.5)
            let phase = tick % every
            let level: Double = [0: 0.9, 1: 0.2, 2: 0.7, 3: 0.35, 4: 0.12][phase] ?? 0
            var dice = Tempest.Dice(tick / every)
            let at = UnitPoint(x: 0.15 + 0.7 * dice.next(), y: 0.1 + 0.6 * dice.next())
            RadialGradient(colors: [Color(nsColor: Tempest.flash).opacity(0.35), Color(nsColor: Tempest.plasma).opacity(0.18),
                                    colour.opacity(0)],
                           center: at, startRadius: 0, endRadius: 160)
                .opacity(level)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - the kit

/// The header: the icon in a charged diamond inside a ring of current with
/// sparks riding it; the title in heavy italic capitals live with current; a
/// line of current under it; rain and sheet lightning behind.
struct TempestHeader<Trailing: View>: View {
    let icon: String
    let title: String
    var subtitle: String?
    let palette: KitPalette
    let trailing: Trailing

    @State private var arrived = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                CrackleRing(colour: palette.accent, live: arrived)
                    .frame(width: 50, height: 50)
                DiamondShape()
                    .fill(LinearGradient(colors: [palette.highlight.opacity(0.5), palette.accent.opacity(0.35),
                                                  Color(nsColor: Tempest.plasma).opacity(0.3)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(DiamondShape().stroke(palette.highlight, lineWidth: 1.2))
                    .shadow(color: palette.accent, radius: 8)
                    .shadow(color: Color(nsColor: Tempest.plasma).opacity(0.6), radius: 14)
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(color: palette.accent, radius: 4)
                    .symbolEffect(.bounce, value: arrived)
            }
            .frame(width: 50, height: 50)
            .scaleEffect(arrived ? 1 : 1.7)
            .opacity(arrived ? 1 : 0)

            VStack(alignment: .leading, spacing: 2) {
                FlickeringText(text: title.uppercased(), font: .system(size: 18, weight: .heavy).italic().width(.condensed),
                               colours: [.white, palette.highlight, palette.accent], glow: palette.accent)
                    .tracking(1.2)
                if let subtitle {
                    HStack(spacing: 4) {
                        BoltShape()
                            .fill(Color(nsColor: Tempest.bolt))
                            .frame(width: 6, height: 10)
                            .shadow(color: Color(nsColor: Tempest.bolt), radius: 3)
                        Text(subtitle)
                            .font(.system(size: 10.5, weight: .semibold).width(.condensed))
                            .foregroundColor(palette.foreground.opacity(0.7))
                            .contentTransition(.numericText())
                    }
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background {
            ZStack {
                SheetLightning(colour: palette.accent)
                RainStreaks(colour: palette.accent.opacity(0.4), count: 12)
            }
        }
        .overlay(alignment: .bottom) {
            CurrentLine(colour: palette.accent, live: arrived)
                .frame(height: 7)
                .padding(.horizontal, 18)
                .opacity(arrived ? 1 : 0)
        }
        .onAppear {
            // a strike: in at once, no easing
            withAnimation(.spring(response: 0.2, dampingFraction: 0.5).delay(0.05)) { arrived = true }
        }
    }
}

/// The armed row: charged — electric blue fading into plasma, a border of
/// live current twitching round it, a bolt at its leading edge.
struct TempestCard: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let palette: KitPalette
    let highlight: Namespace.ID

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(palette.accent.opacity(hovered ? 0.12 : 0.04))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.accent.opacity(hovered ? 0.45 : 0), lineWidth: 0.8))
                    if selected {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(LinearGradient(colors: [palette.accent.opacity(0.38), Color(nsColor: Tempest.plasma).opacity(0.16),
                                                              palette.highlight.opacity(0.05)],
                                                     startPoint: .leading, endPoint: .trailing))
                                .shadow(color: palette.accent.opacity(0.7), radius: 10)
                            LiveBorder(shape: RoundedRectangle(cornerRadius: 6), colour: palette.accent)
                                .padding(-2)
                            HStack {
                                BoltShape()
                                    .fill(Color(nsColor: Tempest.bolt))
                                    .frame(width: 8, height: 14)
                                    .shadow(color: Color(nsColor: Tempest.bolt), radius: 5)
                                    .offset(x: -11)
                                Spacer()
                            }
                        }
                        .matchedGeometryEffect(id: "kit-armed", in: highlight)
                    }
                }
            }
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: selected)
            .animation(.kHover, value: hovered)
    }
}

/// The icon diamond: dark at rest; charged, lit, and ringed with current
/// while live.
struct TempestIconBubble: View {
    let symbol: String
    let active: Bool
    let palette: KitPalette
    let size: CGFloat

    var body: some View {
        ZStack {
            if active {
                CrackleRing(colour: palette.accent)
                    .frame(width: size + 12, height: size + 12)
            }
            DiamondShape()
                .fill(active
                      ? AnyShapeStyle(LinearGradient(colors: [.white, palette.highlight, palette.accent],
                                                     startPoint: .top, endPoint: .bottom))
                      : AnyShapeStyle(LinearGradient(colors: [palette.accent.opacity(0.16), Color(nsColor: Tempest.plasma).opacity(0.08)],
                                                     startPoint: .top, endPoint: .bottom)))
                .overlay(DiamondShape().stroke(palette.accent.opacity(active ? 1 : 0.55), lineWidth: 1))
                .shadow(color: palette.accent.opacity(active ? 0.95 : 0), radius: 9)
                .shadow(color: Color(nsColor: Tempest.plasma).opacity(active ? 0.6 : 0), radius: 16)
                .frame(width: size, height: size)
            Image(systemName: symbol)
                .font(.system(size: size * 0.32, weight: .bold))
                .foregroundColor(active ? Color(nsColor: Tempest.slate) : palette.foreground.opacity(0.8))
                .symbolEffect(.bounce, value: active)
        }
        .frame(width: size + 12, height: size + 12)
        .animation(.spring(response: 0.2, dampingFraction: 0.55), value: active)
    }
}

/// The toggle: a dark channel, and a bolt that strikes across it; on, the
/// channel is charged — current arcing along it, its border live.
struct TempestToggle: View {
    let isOn: Bool
    let travelling: Bool
    let palette: KitPalette

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            RoundedRectangle(cornerRadius: 5)
                .fill(isOn
                      ? AnyShapeStyle(LinearGradient(colors: [Color(nsColor: Tempest.plasma).opacity(0.35), palette.accent.opacity(0.45)],
                                                     startPoint: .leading, endPoint: .trailing))
                      : AnyShapeStyle(Color.white.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(isOn ? palette.accent.opacity(0.5) : palette.dim, lineWidth: 1))
                .shadow(color: isOn ? palette.accent : .clear, radius: 8)
            if isOn {
                CurrentLine(colour: palette.highlight, roughness: 0.1)
                    .frame(height: 12)
                    .padding(.horizontal, 6)
                    .opacity(0.8)
                LiveBorder(shape: RoundedRectangle(cornerRadius: 5), colour: palette.accent, amplitude: 1.6, core: 0.8)
                    .padding(-1.5)
            }
            BoltShape()
                .fill(isOn ? Color(nsColor: Tempest.bolt) : palette.foreground.opacity(0.5))
                .shadow(color: isOn ? Color(nsColor: Tempest.bolt) : .clear, radius: 6)
                .shadow(color: isOn ? .white.opacity(0.6) : .clear, radius: 2)
                .frame(width: travelling ? 17 : 11, height: 16)
                .padding(.horizontal, 5)
        }
        .frame(width: 44, height: 22)
        .contentShape(Rectangle())
    }
}

/// A status word beside a charged diamond.
struct TempestPill: View {
    let text: String
    let lit: Bool
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 5) {
            BoltShape()
                .fill(lit ? Color(nsColor: Tempest.bolt) : palette.dim.opacity(0.6))
                .frame(width: 6, height: 10)
                .shadow(color: lit ? Color(nsColor: Tempest.bolt) : .clear, radius: 4)
            Text(text.uppercased())
                .font(.system(size: 9.5, weight: .heavy).italic().width(.condensed))
                .tracking(0.8)
        }
        .foregroundColor(lit ? .white : palette.dim)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(lit
                      ? AnyShapeStyle(LinearGradient(colors: [palette.accent.opacity(0.35), Color(nsColor: Tempest.plasma).opacity(0.2)],
                                                     startPoint: .leading, endPoint: .trailing))
                      : AnyShapeStyle(Color.white.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(palette.accent.opacity(lit ? 0.85 : 0.2), lineWidth: 0.8))
        )
        .shadow(color: lit ? palette.accent.opacity(0.7) : .clear, radius: 6)
        .animation(.spring(response: 0.2, dampingFraction: 0.55), value: lit)
    }
}

/// Keys on charged plates, labels in condensed capitals.
struct TempestHints: View {
    let hints: [(key: String, label: String)]
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                HStack(spacing: 5) {
                    Text(hint.key.uppercased())
                        .font(.system(size: 10, weight: .heavy).italic().width(.condensed))
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .frame(minHeight: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(LinearGradient(colors: [palette.accent.opacity(0.4), Color(nsColor: Tempest.plasma).opacity(0.25)],
                                                     startPoint: .top, endPoint: .bottom))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(palette.highlight.opacity(0.8), lineWidth: 0.9))
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(Color(nsColor: Tempest.bolt)).frame(height: 1.2).padding(.horizontal, 3)
                                        .shadow(color: Color(nsColor: Tempest.bolt), radius: 2)
                                }
                                .shadow(color: palette.accent.opacity(0.8), radius: 5)
                        )
                    Text(hint.label.uppercased())
                        .font(.system(size: 9.5, weight: .semibold).width(.condensed))
                        .tracking(0.8)
                        .foregroundColor(palette.foreground.opacity(0.7))
                }
            }
        }
        .lineLimit(1)
    }
}

/// The empty state: a thundercloud lit from inside now and then, a forked
/// bolt coming out of it when it flashes, rain falling.
struct TempestEmpty: View {
    let palette: KitPalette

    var body: some View {
        TimelineView(.periodic(from: .now, by: Motion.reduced ? 3600 : 0.08)) { context in
            let tick = Int(context.date.timeIntervalSinceReferenceDate * 12.5)
            let phase = tick % 37
            let lit = phase == 0 || phase == 2 || phase == 3
            let glow = phase < 8 ? 1 - Double(phase) / 8 : 0
            ZStack {
                RainStreaks(colour: palette.accent.opacity(0.75), count: 16)
                    .frame(width: 150, height: 120)
                    .offset(y: 44)
                Canvas { ctx, size in
                    guard lit else { return }
                    let bolt = Tempest.lightning(from: CGPoint(x: size.width * 0.52, y: 42),
                                                 to: CGPoint(x: size.width * 0.42, y: size.height - 4),
                                                 seed: tick / 37, roughness: 0.32, forks: 3)
                    ctx.stroke(Path(bolt), with: .color(Color(nsColor: Tempest.bolt).opacity(0.35)), lineWidth: 7)
                    electrify(ctx, Path(bolt), colour: palette.accent, core: 1.6)
                }
                .frame(width: 160, height: 170)
                .offset(y: 40)
                Image(systemName: "cloud.fill")
                    .font(.system(size: 96, weight: .regular))
                    .foregroundStyle(LinearGradient(colors: [palette.dim, Color(nsColor: Tempest.plasma).opacity(0.5),
                                                             Color(nsColor: Tempest.slate)],
                                                    startPoint: .top, endPoint: .bottom))
                    .shadow(color: palette.accent.opacity(0.3 + 0.7 * glow), radius: 8 + 22 * glow)
                    .overlay(
                        Image(systemName: "cloud.fill")
                            .font(.system(size: 96, weight: .regular))
                            .foregroundColor(.white)
                            .opacity(lit ? 0.55 : 0.12 * glow)
                    )
            }
        }
    }
}
