import AppKit
import QuartzCore
import SwiftUI

/// The Astral theme: the cosmos as something woven.
///
/// Where Eclipse is one moment in the sky and Arcane is a spell written on
/// it, Astral is the magic the sky is made of: a nebula in starlight blue,
/// hydrogen rose and oxygen teal, a guiding star with its light split in four
/// long points, an astrolabe turning round it, and fine threads of light that
/// run between the stars and through them.
///
/// Three parts make everything in it, large and small: the four-point star
/// (a panel's outline, how it opens, the bar's mark on a workspace, a toggle's
/// knob), the thread (the bar's foot, the rule under a title, light running
/// round an edge) and the astrolabe (behind menus, in the frame's corner,
/// round the album cover).
///
/// Like the other flagships, everything always on screen is still between
/// moments, and stirs together on the wall clock (`gustPeriod`).
public enum Astral {
    public private(set) static var active = false
    /// Blue-giant starlight: the accent.
    static var star = NSColor(red: 0.561, green: 0.706, blue: 1, alpha: 1)
    /// Hydrogen rose: the highlight.
    static var rose = NSColor(red: 0.949, green: 0.624, blue: 0.835, alpha: 1)
    /// Oxygen teal (the theme's mid).
    static var teal = NSColor(red: 0.486, green: 0.941, blue: 0.831, alpha: 1)
    /// The ground (the theme's background, opaque).
    static var ground = NSColor(red: 0.024, green: 0.031, blue: 0.094, alpha: 1)
    /// The dark between: the accent sunk toward the ground, and turned a
    /// little to the rose.
    static var violet = NSColor(red: 0.42, green: 0.38, blue: 0.82, alpha: 1)
    /// A star's own white, a little cold.
    static let white = NSColor(red: 0.95, green: 0.97, blue: 1, alpha: 1)

    /// How far a panel's edges sit in from its four tips.
    static let panelFlare: CGFloat = 8
    /// How often the sky stirs, shared so every display rests at once.
    static let gustPeriod: TimeInterval = 20

    /// The kit's motion.
    static let snap = Animation.spring(response: 0.26, dampingFraction: 0.76)
    /// Slower, for things drawn or turned.
    static let drawn = Animation.timingCurve(0.3, 0, 0.15, 1, duration: 0.6)

    public static func isAstral(_ theme: Theme) -> Bool {
        if let effects = theme.effects?.lowercased() { return effects == "astral" }
        return theme.name?.lowercased() == "astral"
    }

    /// Follow the theme; true when it has just been switched to.
    @discardableResult
    static func update(for theme: Theme) -> Bool {
        let was = active
        active = isAstral(theme)
        guard active else { return false }
        if let colour = theme.accent?.nsColor { star = colour }
        if let colour = theme.highlight?.nsColor { rose = colour }
        if let colour = theme.mid?.nsColor { teal = colour }
        if let colour = theme.background?.nsColor { ground = colour.withAlphaComponent(1) }
        let between = star.blended(withFraction: 0.5, of: rose) ?? star
        violet = between.blended(withFraction: 0.28, of: ground) ?? between
        return !was
    }

    /// The threads' colours, across a skein: teal at its foot, starlight in
    /// the middle, rose at its top. White last, for the light in them.
    static var threadColours: [NSColor] { [teal, star, rose, star, white] }

    /// A thread's colour, `k` from -1 (the foot of the skein) to 1 (its top).
    static func thread(_ k: CGFloat) -> NSColor {
        (k < 0 ? star.blended(withFraction: -k * 0.9, of: teal) : star.blended(withFraction: k, of: rose)) ?? star
    }

    /// Every outline's colours, from the top leading tip to the bottom
    /// trailing one.
    static var outlineColours: [NSColor] {
        [star.withAlphaComponent(0.95), violet.withAlphaComponent(0.55), rose.withAlphaComponent(0.85)]
    }

    // MARK: pieces

    /// A four-point star as light draws one: four long points no wider than a
    /// hair, all their weight at the heart. The lower `slim`, the thinner
    /// (1 is a plain diamond).
    static func spark(centre: CGPoint, radius: CGFloat, slim: CGFloat = 0.42) -> CGPath {
        let path = CGMutablePath()
        let count = 64
        path.addLines(between: (0..<count).map { i in
            let angle = CGFloat(i) / CGFloat(count) * 2 * .pi
            let c = cos(angle), s = sin(angle)
            return CGPoint(x: centre.x + radius * (c < 0 ? -1 : 1) * pow(abs(c), 2 / slim),
                           y: centre.y + radius * (s < 0 ? -1 : 1) * pow(abs(s), 2 / slim))
        })
        path.closeSubpath()
        return path
    }

    /// A star with four long thin points, a hot heart and a little halo, in
    /// a box `size` across.
    static func sparkle(size: CGFloat, colour: NSColor) -> CALayer {
        let holder = CALayer()
        holder.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let halo = Dusk.nebula(colour, alpha: 0.75)
        halo.frame = holder.bounds.insetBy(dx: size * 0.16, dy: size * 0.16)
        holder.addSublayer(halo)
        let centre = CGPoint(x: size / 2, y: size / 2)
        for (radius, slim, tint) in [(size / 2, CGFloat(0.42), colour), (size * 0.36, CGFloat(0.4), white)] {
            let points = CAShapeLayer()
            points.frame = holder.bounds
            points.path = spark(centre: centre, radius: radius, slim: slim)
            points.fillColor = tint.cgColor
            holder.addSublayer(points)
        }
        return holder
    }

    /// One flash of a layer that rests at `opacity`: lit, turned a little,
    /// and back.
    static func flash(_ layer: CALayer, delay: Double = 0, scale: CGFloat = 1.7, duration: Double = 0.9) {
        guard !Motion.reduced else { return }
        let rest = layer.opacity
        let light = CAKeyframeAnimation(keyPath: "opacity")
        light.values = [rest, 1, rest]
        light.keyTimes = [0, 0.25, 1]
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = [1, scale, 1]
        grow.keyTimes = [0, 0.25, 1]
        let group = CAAnimationGroup()
        group.animations = [light, grow]
        group.duration = duration
        group.beginTime = CACurrentMediaTime() + delay
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(group, forKey: "flash")
    }

    /// A thread of a skein `size` big, `k` from -1 (its foot) to 1 (its top),
    /// on long slow waves; the skein is pinched shut at `pinch` of its width.
    static func strand(_ k: CGFloat, size: CGSize, pinch: CGFloat, step: CGFloat = 6) -> CGPath {
        let path = CGMutablePath()
        guard size.width > 1, size.height > 1 else { return path }
        let count = max(8, Int(size.width / step))
        path.addLines(between: (0...count).map { i in
            let u = CGFloat(i) / CGFloat(count)
            let d = u - pinch
            let open = 1 - exp(-d * d * 14)
            let middle = 0.5 + open * 0.16 * sin(d * 5.2 + (d < 0 ? 0.4 : -0.4))
            let spread = open * (0.27 * k + 0.07 * sin(d * 9 + k * 4.2) + 0.03 * sin(d * 21 - k * 7))
            return CGPoint(x: u * size.width, y: (middle + spread) * size.height)
        })
        return path
    }

    /// A star polygon: `points` round a circle, each joined to the one `step`
    /// on, in one stroke.
    static func polygram(points: Int, step: Int, radius: CGFloat, centre: CGPoint) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: (0..<points).map { i in
            let angle = CGFloat(i * step % points) / CGFloat(points) * 2 * .pi + .pi / 2
            return CGPoint(x: centre.x + cos(angle) * radius, y: centre.y + sin(angle) * radius)
        })
        path.closeSubpath()
        return path
    }

    /// The marks round an astrolabe's rim, inward from `radius`.
    static func ticks(count: Int, radius: CGFloat, centre: CGPoint) -> CGPath {
        let path = CGMutablePath()
        for i in 0..<count {
            let angle = CGFloat(i) / CGFloat(count) * 2 * .pi
            let length = radius * (i % 10 == 0 ? 0.09 : i % 5 == 0 ? 0.055 : 0.028)
            let c = cos(angle), s = sin(angle)
            path.move(to: CGPoint(x: centre.x + c * radius, y: centre.y + s * radius))
            path.addLine(to: CGPoint(x: centre.x + c * (radius - length), y: centre.y + s * (radius - length)))
        }
        return path
    }

    // MARK: particles

    /// Stardust: little four-point stars in the theme's colours, winking out
    /// as they drift, and motes between them.
    static func stardust(rate: Float, velocity: CGFloat, lifetime: Float, scale: CGFloat) -> [CAEmitterCell] {
        [(white, Arcane.twinkle, Float(0.35)), (star, Arcane.twinkle, Float(0.3)), (rose, Arcane.twinkle, Float(0.15)),
         (teal, Arcane.mote, Float(0.2)), (star, Arcane.mote, Float(0.3))].map { colour, image, share in
            let sparkles = image === Arcane.twinkle
            let cell = Arcane.cell(image, colour: colour, birthRate: rate * share, lifetime: lifetime,
                                   velocity: velocity, scale: sparkles ? scale : scale * 0.5)
            cell.emissionRange = .pi * 2
            cell.yAcceleration = 0
            cell.spin = 0
            cell.spinRange = sparkles ? 0.8 : 0
            cell.scaleSpeed = -scale * 0.3
            cell.alphaSpeed = -1 / lifetime
            return cell
        }
    }
}

// MARK: - the astrolabe

/// The astrolabe, in layers: a doubled rim with its marks and twelve stars set
/// in it, turning; a seven-pointed figure of one long thread inside, turning
/// the other way; and, when asked, two tilted orbits with a planet on each.
final class AstrolabeLayer {
    let layer = CALayer()
    private let outer = CALayer()
    private let inner = CALayer()
    private let rim = CAShapeLayer()
    private let ticks = CAShapeLayer()
    private let figure = CAShapeLayer()
    private let small = CAShapeLayer()
    private let bigStars = CALayer()
    private var orbits: [(ring: CAShapeLayer, planet: CALayer, holder: CALayer)] = []
    private var radius: CGFloat = 0

    init(ink: NSColor, spark: NSColor, orbits withOrbits: Bool = false) {
        for (shape, alpha, width) in [(rim, CGFloat(0.9), CGFloat(0.9)), (ticks, 0.7, 0.8), (figure, 0.45, 0.7),
                                      (small, 0.45, 0.7)] {
            shape.fillColor = nil
            shape.strokeColor = ink.withAlphaComponent(alpha).cgColor
            shape.lineWidth = width
        }
        outer.addSublayer(rim)
        outer.addSublayer(ticks)
        for i in 0..<12 {
            let bright = i % 3 == 0
            let star = Astral.sparkle(size: bright ? 15 : 6, colour: bright ? spark : Astral.white)
            bigStars.addSublayer(star)
        }
        outer.addSublayer(bigStars)
        inner.addSublayer(figure)
        inner.addSublayer(small)
        layer.addSublayer(inner)
        layer.addSublayer(outer)
        guard withOrbits else { return }
        for index in 0..<2 {
            let holder = CALayer()
            let ring = CAShapeLayer()
            ring.fillColor = nil
            ring.strokeColor = (index == 0 ? spark : Astral.teal).withAlphaComponent(0.5).cgColor
            ring.lineWidth = 0.8
            holder.addSublayer(ring)
            let planet = Dusk.starLayer(size: 4.5, colour: index == 0 ? spark : Astral.teal, bright: false)
            holder.addSublayer(planet)
            layer.addSublayer(holder)
            orbits.append((ring, planet, holder))
        }
    }

    /// Lay it out `radius` big round the middle of its own square.
    func fit(radius: CGFloat) {
        guard radius != self.radius else { return }
        self.radius = radius
        let box = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        let centre = CGPoint(x: radius, y: radius)
        layer.bounds = box
        for sub in [outer, inner] {
            sub.bounds = box
            sub.position = centre
        }
        for sub in [rim, ticks, figure, small, bigStars] as [CALayer] { sub.frame = box }
        func circle(_ r: CGFloat) -> CGRect { CGRect(x: radius - r, y: radius - r, width: r * 2, height: r * 2) }
        let rings = CGMutablePath()
        rings.addEllipse(in: circle(radius - 8))
        rings.addEllipse(in: circle((radius - 8) * 0.955))
        rim.path = rings
        ticks.path = Astral.ticks(count: radius < 60 ? 60 : 120, radius: (radius - 8) * 0.955, centre: centre)
        figure.path = Astral.polygram(points: 7, step: 3, radius: (radius - 8) * 0.8, centre: centre)
        small.path = CGPath(ellipseIn: circle((radius - 8) * 0.8), transform: nil)
        for (i, star) in (bigStars.sublayers ?? []).enumerated() {
            let angle = CGFloat(i) / 12 * 2 * .pi
            star.position = CGPoint(x: radius + cos(angle) * (radius - 8), y: radius + sin(angle) * (radius - 8))
            star.setAffineTransform(CGAffineTransform(rotationAngle: angle))
        }
        for (index, orbit) in orbits.enumerated() {
            orbit.holder.bounds = box
            orbit.holder.position = centre
            orbit.holder.setAffineTransform(CGAffineTransform(rotationAngle: index == 0 ? 0.5 : -0.75))
            let across = radius * (index == 0 ? 1.08 : 0.96), up = radius * (index == 0 ? 0.36 : 0.5)
            orbit.ring.frame = box
            orbit.ring.path = CGPath(ellipseIn: CGRect(x: radius - across, y: radius - up, width: across * 2, height: up * 2),
                                     transform: nil)
            orbit.planet.position = CGPoint(x: radius + across * 0.8, y: radius + up * 0.6)
        }
    }

    /// Turn, once round in `period` seconds, for as long as it's on screen:
    /// for menus. (Always-on surfaces `nudge` it instead.)
    func turn(period: Double) {
        guard !Motion.reduced else { return }
        for (sub, way, time) in [(outer, CGFloat(1), period), (inner, CGFloat(-1), period * 0.7)] {
            let spin = CABasicAnimation(keyPath: "transform.rotation")
            spin.fromValue = 0
            spin.toValue = way * 2 * .pi
            spin.duration = time
            spin.repeatCount = .infinity
            sub.add(spin.ambient(), forKey: "turn")
        }
        for (index, orbit) in orbits.enumerated() {
            guard let path = orbit.ring.path else { continue }
            let ride = CAKeyframeAnimation(keyPath: "position")
            ride.path = path
            ride.calculationMode = .paced
            ride.duration = period * (index == 0 ? 0.3 : 0.45)
            ride.repeatCount = .infinity
            orbit.planet.add(ride.ambient(), forKey: "ride")
        }
    }

    func stop() {
        for sub in [outer, inner] { sub.removeAnimation(forKey: "turn") }
        for orbit in orbits { orbit.planet.removeAnimation(forKey: "ride") }
    }

    /// One slow step round, like a clock's, and still again.
    func nudge(by angle: CGFloat, over duration: Double = 3) {
        guard !Motion.reduced else { return }
        for (sub, way) in [(outer, CGFloat(1)), (inner, CGFloat(-1.6))] {
            let now = (sub.value(forKeyPath: "transform.rotation.z") as? CGFloat) ?? 0
            let next = now + way * angle
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            sub.setValue(next, forKeyPath: "transform.rotation.z")
            CATransaction.commit()
            let step = CABasicAnimation(keyPath: "transform.rotation.z")
            step.fromValue = now
            step.toValue = next
            step.duration = duration
            step.timingFunction = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.2, 1)
            sub.add(step.ambient(), forKey: "nudge")
        }
    }

    /// Draw it in: the rim, then the figure in one long thread, the stars
    /// catching one after another round it.
    func weave(after delay: Double, over duration: Double = 1) {
        guard !Motion.reduced else { return }
        let now = CACurrentMediaTime()
        for (index, shape) in [rim, small, figure, ticks].enumerated() {
            let trace = CABasicAnimation(keyPath: "strokeEnd")
            trace.fromValue = 0
            trace.toValue = 1
            trace.duration = duration
            trace.beginTime = now + delay + Double(index) * 0.06
            trace.fillMode = .backwards
            trace.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.1, 1)
            shape.add(trace, forKey: "weave")
        }
        for (i, star) in (bigStars.sublayers ?? []).enumerated() {
            let out = CAKeyframeAnimation(keyPath: "opacity")
            out.values = [0, 1, 1]
            out.keyTimes = [0, 0.5, 1]
            out.duration = 0.3
            out.beginTime = now + delay + duration * 0.8 * Double(i) / 12
            out.fillMode = .backwards
            star.add(out, forKey: "out")
        }
    }
}

// MARK: - the skein

/// A skein of threads of light, drawn once and still, with a light that can be
/// sent sliding along each of them.
final class AstralSkein {
    let layer = CALayer()
    private var threads: [(k: CGFloat, line: CAShapeLayer, light: CAShapeLayer)] = []

    init(count: Int, alpha: CGFloat, width: CGFloat = 0.8) {
        for i in 0..<count {
            let k = count == 1 ? 0 : CGFloat(i) / CGFloat(count - 1) * 2 - 1
            let line = CAShapeLayer(), light = CAShapeLayer()
            for shape in [line, light] {
                shape.fillColor = nil
                shape.lineWidth = width
                shape.lineCap = .round
                layer.addSublayer(shape)
            }
            line.strokeColor = Astral.thread(k).withAlphaComponent(alpha * (i % 2 == 0 ? 1 : 0.6)).cgColor
            light.strokeColor = (Astral.thread(k).blended(withFraction: 0.65, of: Astral.white) ?? Astral.white).cgColor
            light.lineWidth = width + 0.5
            light.opacity = 0
            threads.append((k, line, light))
        }
    }

    func fit(_ frame: CGRect, pinch: CGFloat) {
        layer.frame = frame
        for thread in threads {
            let path = Astral.strand(thread.k, size: frame.size, pinch: pinch)
            for shape in [thread.line, thread.light] {
                shape.frame = CGRect(origin: .zero, size: frame.size)
                shape.path = path
            }
        }
    }

    /// The threads drawn across, one after another.
    func weave(after delay: Double, over duration: Double = 0.9) {
        guard !Motion.reduced else { return }
        for (index, thread) in threads.enumerated() {
            let trace = CABasicAnimation(keyPath: "strokeEnd")
            trace.fromValue = 0
            trace.toValue = 1
            trace.duration = duration
            trace.beginTime = CACurrentMediaTime() + delay + Double(index) * 0.05
            trace.fillMode = .backwards
            trace.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.1, 1)
            thread.line.add(trace, forKey: "weave")
        }
    }

    /// Light sent along the threads, each in its own time.
    func pluck(duration: Double = 2.2, length: CGFloat = 0.12) {
        guard !Motion.reduced else { return }
        for (index, thread) in threads.enumerated() {
            let tail = CABasicAnimation(keyPath: "strokeStart")
            tail.fromValue = -length
            tail.toValue = 1
            let head = CABasicAnimation(keyPath: "strokeEnd")
            head.fromValue = 0
            head.toValue = 1 + length
            let show = CAKeyframeAnimation(keyPath: "opacity")
            show.values = [0, 1, 1, 0]
            show.keyTimes = [0, 0.12, 0.85, 1]
            let group = CAAnimationGroup()
            group.animations = [tail, head, show]
            group.duration = duration * (1 + 0.12 * Double((index * 3) % 4))
            group.beginTime = CACurrentMediaTime() + 0.09 * Double((index * 2) % 5)
            group.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.4, 1)
            thread.light.add(group, forKey: "pluck")
        }
    }
}

// MARK: - light round an edge

/// The light that goes round an Astral outline: from the middle of each edge
/// both ways to the corners, where it lights a star on each tip.
final class AstralEdgeLight {
    let layer = CALayer()
    private var runs: [(glow: CAShapeLayer, core: CAShapeLayer)] = []
    private(set) var tips: [CALayer] = []

    init(width: CGFloat = 1.4, tipSize: CGFloat = 46) {
        for index in 0..<8 {
            let colour = index % 4 < 2 ? Astral.star : Astral.rose
            let glow = CAShapeLayer(), core = CAShapeLayer()
            for (shape, tint, line) in [(glow, colour.withAlphaComponent(0.35), width * 4.5), (core, Astral.white, width)] {
                shape.fillColor = nil
                shape.strokeColor = tint.cgColor
                shape.lineWidth = line
                shape.lineCap = .round
                shape.lineJoin = .round
                shape.opacity = 0
                layer.addSublayer(shape)
            }
            runs.append((glow, core))
        }
        tips = (0..<4).map { index in
            let tip = Astral.sparkle(size: tipSize, colour: index == 0 || index == 3 ? Astral.star : Astral.rose)
            tip.opacity = 0
            layer.addSublayer(tip)
            return tip
        }
    }

    /// Round `rect` (in the layer's own coordinates).
    func fit(_ rect: CGRect, style: PanelStyle, tipInset: CGFloat = 0) {
        let paths = PanelGeometry.flareRuns(in: rect, style: style)
        for (run, path) in zip(runs, paths) {
            run.glow.path = path
            run.core.path = path
        }
        let r = rect.insetBy(dx: tipInset, dy: tipInset)
        let corners = [CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY),
                       CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY)]
        for (tip, corner) in zip(tips, corners) { tip.position = corner }
    }

    /// Where the light is, from the middles (0) to the corners (1).
    func place(head: CGFloat, length: CGFloat, opacity: CGFloat) {
        for run in runs {
            for shape in [run.glow, run.core] {
                shape.strokeStart = max(0, min(1, head - length))
                shape.strokeEnd = max(0, min(1, head))
                shape.opacity = Float(opacity)
            }
        }
    }

    func light(tips amount: CGFloat) {
        for tip in tips {
            tip.opacity = Float(min(1, amount * 1.3))
            tip.transform = CATransform3DMakeScale(0.3 + 0.9 * amount, 0.3 + 0.9 * amount, 1)
        }
    }

    /// One run, played: out to the corners, and the tips flash as it lands.
    func play(after delay: Double = 0, duration: Double = 0.7, length: CGFloat = 0.35) {
        guard !Motion.reduced else { return }
        let now = CACurrentMediaTime() + delay
        for run in runs {
            for shape in [run.glow, run.core] {
                let tail = CABasicAnimation(keyPath: "strokeStart")
                tail.fromValue = -length
                tail.toValue = 1
                let head = CABasicAnimation(keyPath: "strokeEnd")
                head.fromValue = 0
                head.toValue = 1 + length
                let show = CAKeyframeAnimation(keyPath: "opacity")
                show.values = [0, 1, 1, 0]
                show.keyTimes = [0, 0.15, 0.8, 1]
                let group = CAAnimationGroup()
                group.animations = [tail, head, show]
                group.duration = duration
                group.beginTime = now
                group.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.3, 1)
                shape.add(group, forKey: "run")
            }
        }
        for tip in tips { Astral.flash(tip, delay: delay + duration * 0.68, scale: 1.25, duration: 0.8) }
    }
}

// MARK: - menus

/// Over an Astral menu: a faint wash of nebula, a few stars, and in its foot's
/// trailing corner the guiding star, the astrolabe turning round it and a
/// skein of threads running through it along the foot. Round the edge, a
/// hairline from starlight to rose, and a small star resting on each tip.
///
/// As the menu opens the astrolabe and the skein are drawn in. While it's
/// open, light slides along the threads now and then, and runs out along the
/// edges to the tips.
final class AstralChromeView: NSView, ThemeChrome {
    private let sky = CALayer()
    private let skyMask = CAShapeLayer()
    private let clouds = [Dusk.nebula(Astral.star, alpha: 0.13), Dusk.nebula(Astral.rose, alpha: 0.12),
                          Dusk.nebula(Astral.teal, alpha: 0.08), Dusk.nebula(Astral.violet, alpha: 0.18)]
    private let dust = CAShapeLayer()
    private var bright: [CALayer] = []
    private let astrolabe = AstrolabeLayer(ink: Astral.star, spark: Astral.rose)
    private var skein = AstralSkein(count: 7, alpha: 0.5)
    /// The skein fades out before it reaches what a menu says, on its leading
    /// side.
    private let skeinFade = CAGradientLayer()
    private let guide = Astral.sparkle(size: 54, colour: Astral.star)
    private let halo = CAShapeLayer()
    private let line = Dusk.GradientLine(width: 1, colours: Astral.outlineColours, start: CGPoint(x: 0, y: 1),
                                         end: CGPoint(x: 1, y: 0))
    private let edge = AstralEdgeLight(width: 1.2, tipSize: 34)
    private var tips: [CALayer] = []
    private var recurring: [Recurring] = []

    /// On the bar's plate: the outline, its tips and a low skein, stirring
    /// only with the sky's gusts, since it's always on screen.
    var compact = false {
        didSet {
            guard compact, !oldValue else { return }
            for sub in clouds + bright + [dust, astrolabe.layer, guide] as [CALayer] { sub.isHidden = true }
            skein.layer.removeFromSuperlayer()
            skein = AstralSkein(count: 5, alpha: 0.26, width: 0.7)
            sky.addSublayer(skein.layer)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        skyMask.fillColor = NSColor.black.cgColor
        sky.mask = skyMask
        layer?.addSublayer(sky)
        for cloud in clouds { sky.addSublayer(cloud) }
        dust.fillColor = Astral.white.withAlphaComponent(0.4).cgColor
        sky.addSublayer(dust)
        bright = (0..<5).map { index in
            let star = Astral.sparkle(size: index % 2 == 0 ? 13 : 9, colour: index % 3 == 1 ? Astral.rose : Astral.star)
            star.opacity = 0.55
            sky.addSublayer(star)
            return star
        }
        astrolabe.layer.opacity = 0.26
        sky.addSublayer(astrolabe.layer)
        sky.addSublayer(skein.layer)
        guide.opacity = 0.6
        skeinFade.colors = [NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.25).cgColor, NSColor.black.cgColor]
        skeinFade.locations = [0.1, 0.5, 0.84]
        skeinFade.startPoint = CGPoint(x: 0, y: 0.5)
        skeinFade.endPoint = CGPoint(x: 1, y: 0.5)
        skein.layer.mask = skeinFade
        sky.addSublayer(guide)

        halo.fillColor = nil
        halo.strokeColor = Astral.star.withAlphaComponent(0.25).cgColor
        halo.lineWidth = 1
        halo.shadowColor = Astral.star.cgColor
        halo.shadowRadius = 6
        halo.shadowOpacity = 0.75
        halo.shadowOffset = .zero
        layer?.addSublayer(halo)
        layer?.addSublayer(line.layer)
        layer?.addSublayer(edge.layer)
        tips = (0..<4).map { index in
            let tip = Astral.sparkle(size: 20, colour: index == 0 || index == 3 ? Astral.star : Astral.rose)
            tip.opacity = 0.8
            layer?.addSublayer(tip)
            return tip
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func fit(size: NSSize, style: PanelStyle?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let bounds = CGRect(origin: .zero, size: size)
        let shape = style ?? PanelStyle(radius: 16, filletRadius: 0, flare: Astral.panelFlare)
        let inside = bounds.insetBy(dx: 0.5, dy: 0.5)
        let outline = PanelGeometry.path(in: inside, style: shape)
        sky.frame = bounds
        skyMask.frame = bounds
        skyMask.path = outline
        halo.frame = bounds
        halo.path = outline
        halo.bakeGlow(shape: outline, width: 1)
        line.fit(bounds, path: outline)
        edge.layer.frame = bounds
        edge.fit(inside, style: shape, tipInset: 3)
        // stars rest on the tips only where there are tips
        let tipped = shape.flare > 0 && shape.attachment == .none
        for (tip, corner) in zip(tips, [CGPoint(x: 5, y: size.height - 5), CGPoint(x: size.width - 5, y: size.height - 5),
                                        CGPoint(x: 5, y: 5), CGPoint(x: size.width - 5, y: 5)]) {
            tip.position = corner
            tip.isHidden = !tipped
        }

        if compact {
            skein.fit(CGRect(x: 0, y: 1, width: size.width, height: min(size.height * 0.6, 20)), pinch: 0.5)
            return
        }
        let reach = max(size.width, size.height)
        for (cloud, (x, y, spread)) in zip(clouds, [(CGFloat(0.1), CGFloat(0.95), CGFloat(0.9)), (0.95, 0.7, 0.75),
                                                    (0.55, -0.05, 0.6), (0.85, 0.1, 0.9)]) {
            cloud.frame = CGRect(x: size.width * x - reach * spread / 2, y: size.height * y - reach * spread / 2,
                                 width: reach * spread, height: reach * spread)
        }
        let field = Dusk.starField(count: 70, seed: 1911, band: false)
        dust.frame = bounds
        dust.path = Dusk.dustPath(field, in: bounds)
        for (star, spot) in zip(bright, [(CGFloat(0.12), CGFloat(0.30)), (0.46, 0.86), (0.93, 0.62), (0.30, 0.10), (0.64, 0.42)]) {
            star.position = CGPoint(x: size.width * spot.0, y: size.height * spot.1)
        }
        let heart = CGPoint(x: size.width * 0.84, y: min(80, size.height * 0.22))
        astrolabe.fit(radius: max(60, min(150, min(size.width, size.height) * 0.36)))
        astrolabe.layer.position = heart
        guide.position = heart
        let depth = min(96, size.height * 0.3)
        skein.fit(CGRect(x: 0, y: heart.y - depth / 2, width: size.width, height: depth), pinch: 0.84)
        skeinFade.frame = CGRect(x: 0, y: 0, width: size.width, height: depth)
    }

    func powerOn() {
        guard !Motion.reduced else { return }
        if compact {
            let period = Astral.gustPeriod, next = Recurring.untilNext(period)
            recurring = [
                Recurring(every: period, after: next + 0.3) { [weak self] in self?.skein.pluck(duration: 3) },
                Recurring(every: period, after: next + 1.2) { [weak self] in self?.edge.play(duration: 1.5, length: 0.2) },
            ]
            return
        }
        let arrive = CABasicAnimation(keyPath: "opacity")
        arrive.fromValue = 0
        arrive.duration = 0.5
        arrive.beginTime = CACurrentMediaTime() + 0.08
        arrive.fillMode = .backwards
        sky.add(arrive, forKey: "arrive")
        astrolabe.weave(after: 0.2, over: 1.1)
        astrolabe.turn(period: 90)
        skein.weave(after: 0.15, over: 1)
        Astral.flash(guide, delay: 0.75, scale: 1.6, duration: 1.1)
        for (index, star) in bright.enumerated() {
            Dusk.twinkle(star, period: 2.6 + Double(index) * 0.5, low: 0.3, offset: Double(index) * 0.35)
        }
        recurring = [
            Recurring(every: 7, after: 1.5) { [weak self] in self?.skein.pluck() },
            Recurring(every: 11, after: 5) { [weak self] in
                guard let self else { return }
                self.edge.play(duration: 1)
                for tip in self.tips { Astral.flash(tip, delay: 0.65, scale: 1.5) }
            },
        ]
    }

    func powerOff() { recurring = [] }
}

// MARK: - the frame

/// The frame, per display: a hairline round the opening from starlight to
/// rose, a star on each corner whose light runs a little way along the edges.
/// Behind the windows, stars scattered along the edges and, low in the
/// trailing corner, the astrolabe, with a skein of threads running from it
/// along the foot. Every gust the astrolabe takes one step round, light
/// slides along the threads and runs out along the edges to the corners.
final class AstralFramePanel: FrameOverlayPanel {
    private var recurring: [Recurring] = []

    init(screen: NSScreen, inset: CGFloat, radius: CGFloat) {
        super.init(screen: screen)
        let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        root.wantsLayer = true
        contentView = root
        let bounds = root.bounds
        let opening = bounds.insetBy(dx: inset, dy: inset)
        let outline = CGPath(roundedRect: opening, cornerWidth: radius, cornerHeight: radius, transform: nil)

        let halo = CAShapeLayer()
        halo.frame = bounds
        halo.path = outline
        halo.fillColor = nil
        halo.strokeColor = Astral.star.withAlphaComponent(0.18).cgColor
        halo.lineWidth = 1
        halo.shadowColor = Astral.star.cgColor
        halo.shadowRadius = 7
        halo.shadowOpacity = 0.7
        halo.shadowOffset = .zero
        halo.bakeGlow(shape: outline, width: 1)
        root.layer?.addSublayer(halo)
        let line = Dusk.GradientLine(width: 1, colours: Astral.outlineColours, start: CGPoint(x: 0, y: 1),
                                     end: CGPoint(x: 1, y: 0))
        line.fit(bounds, path: outline)
        root.layer?.addSublayer(line.layer)

        // a star on each corner, on the curve
        let onCurve = radius * 0.29
        let r = opening.insetBy(dx: onCurve, dy: onCurve)
        let corners = [CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY),
                       CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY)]
        var stars: [CALayer] = []
        for (index, corner) in corners.enumerated() {
            let star = Astral.sparkle(size: 30, colour: index == 0 || index == 3 ? Astral.star : Astral.rose)
            star.position = corner
            star.opacity = 0.85
            root.layer?.addSublayer(star)
            stars.append(star)
        }
        let edge = AstralEdgeLight(width: 1.3, tipSize: 1)
        edge.layer.frame = bounds
        edge.fit(opening, style: PanelStyle(radius: 0, filletRadius: 0))
        root.layer?.addSublayer(edge.layer)

        let sky = backdrop.root.layer
        // stars along the edges, baked into one layer
        var rng = Dusk.Random(UInt64(bounds.width * 3 + bounds.height))
        let dots = CGMutablePath()
        var bright: [CALayer] = []
        for index in 0..<56 {
            let along = rng.unit(), far = rng.unit()
            let band = 14 + 90 * far * far
            let point: CGPoint
            switch index % 4 {
            case 0: point = CGPoint(x: opening.minX + opening.width * along, y: opening.maxY - 30 - band)
            case 1: point = CGPoint(x: opening.minX + opening.width * along, y: opening.minY + band)
            case 2: point = CGPoint(x: opening.minX + band, y: opening.minY + opening.height * along)
            default: point = CGPoint(x: opening.maxX - band, y: opening.minY + opening.height * along)
            }
            if index % 8 == 0 {
                let star = Astral.sparkle(size: rng.range(10, 18), colour: index % 16 == 0 ? Astral.rose : Astral.star)
                star.position = point
                star.opacity = 0.5
                bright.append(star)
            } else {
                let size = rng.range(0.5, 1.2)
                dots.addEllipse(in: CGRect(x: point.x - size, y: point.y - size, width: size * 2, height: size * 2))
            }
        }
        let field = CAShapeLayer()
        field.frame = bounds
        field.path = dots
        field.fillColor = Astral.white.withAlphaComponent(0.65).cgColor
        sky?.addSublayer(field)
        for star in bright { sky?.addSublayer(star) }

        let heart = CGPoint(x: opening.maxX - 118, y: opening.minY + 112)
        let skein = AstralSkein(count: 7, alpha: 0.4)
        skein.fit(CGRect(x: opening.minX, y: heart.y - 60, width: opening.width, height: 120),
                  pinch: (heart.x - opening.minX) / max(opening.width, 1))
        sky?.addSublayer(skein.layer)
        let astrolabe = AstrolabeLayer(ink: Astral.star, spark: Astral.rose, orbits: true)
        astrolabe.fit(radius: 84)
        astrolabe.layer.position = heart
        astrolabe.layer.opacity = 0.7
        sky?.addSublayer(astrolabe.layer)
        let guide = Astral.sparkle(size: 78, colour: Astral.star)
        guide.position = heart
        guide.opacity = 0.9
        sky?.addSublayer(guide)

        guard !Motion.reduced else { return }
        let period = Astral.gustPeriod, next = Recurring.untilNext(period)
        recurring = [
            Recurring(every: period, after: next) { [weak guide] in
                guard let guide else { return }
                Astral.flash(guide, scale: 1.35, duration: 1.8)
            },
            Recurring(every: period, after: next + 0.1) { astrolabe.nudge(by: .pi / 30) },
            Recurring(every: period, after: next + 0.3) { skein.pluck(duration: 3) },
            Recurring(every: period, after: next + 0.8) {
                edge.play(duration: 1.6, length: 0.18)
                for star in stars { Astral.flash(star, delay: 1.1, scale: 1.7, duration: 1.2) }
            },
            Recurring(every: period, after: next + 0.5) {
                for (index, star) in bright.enumerated() { Dusk.glint(star, delay: Double(index) * 0.3) }
            },
        ]
    }
}

// MARK: - the bar

/// Along the bar's foot: three threads woven round each other, and when the
/// sky stirs, light sliding along them.
struct AstralBarTrim: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { AstralBarTrimView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class AstralBarTrimView: NSView {
    private let skein = AstralSkein(count: 5, alpha: 0.7, width: 0.8)
    private let fade = CAGradientLayer()
    private var gust: Recurring?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(skein.layer)
        fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        fade.locations = [0, 0.18, 0.82, 1]
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.mask = fade
        guard !Motion.reduced else { return }
        gust = Recurring(every: Astral.gustPeriod, after: Recurring.untilNext(Astral.gustPeriod) + 0.3) { [weak self] in
            self?.skein.pluck(duration: 3)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        skein.fit(bounds, pinch: 0.5)
        CATransaction.commit()
    }
}

/// The workspace you're on: a fine ring with the guiding star's four points
/// through it, opening as it arrives.
struct AstralMark: View {
    let colour: Color

    @State private var open = false

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [colour.opacity(0.34), colour.opacity(0.08)], center: .center,
                                     startRadius: 0, endRadius: 11))
                .frame(width: 20, height: 20)
            Circle()
                .stroke(LinearGradient(colors: [colour, Color(nsColor: Astral.rose)], startPoint: .topLeading,
                                       endPoint: .bottomTrailing), lineWidth: 1)
                .frame(width: 20, height: 20)
            // the points start at the ring, clear of the number in it
            SparkShape()
                .fill(LinearGradient(colors: [Color(nsColor: Astral.white), colour], startPoint: .top, endPoint: .bottom))
                .frame(width: 31, height: 31)
                .mask {
                    Rectangle().overlay(Circle().frame(width: 19, height: 19).blendMode(.destinationOut)).compositingGroup()
                        .frame(width: 36, height: 36)
                }
                .scaleEffect(open ? 1 : 0.5)
                .rotationEffect(.degrees(open ? 0 : -45))
        }
        .frame(width: 20, height: 20)
        .shadow(color: colour.opacity(0.6), radius: 4)
        .onAppear {
            guard !Motion.reduced else {
                open = true
                return
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { open = true }
        }
    }
}

// MARK: - the focused window

/// Round the focused window: a hairline from starlight to rose with a low
/// glow, a star on each corner. Focus landing sends light out from the
/// middle of every edge to the corners, where the stars catch; each half gust
/// it happens again, slower.
final class AstralFocusChrome: FocusChrome {
    private let halo = CAShapeLayer()
    private let line = Dusk.GradientLine(width: 1, colours: Astral.outlineColours, start: CGPoint(x: 0, y: 1),
                                         end: CGPoint(x: 1, y: 0))
    private let edge: AstralEdgeLight
    private var stars: [CALayer] = []
    private var recurring: Recurring?

    override init(config: WindowBorderConfig) {
        edge = AstralEdgeLight(width: CGFloat(config.width) + 0.4, tipSize: 1)
        super.init(config: config)
        halo.fillColor = nil
        halo.strokeColor = Astral.star.withAlphaComponent(0.3).cgColor
        halo.shadowColor = Astral.star.cgColor
        halo.shadowRadius = 6 + 5 * CGFloat(min(glow, 2))
        halo.shadowOpacity = min(1, 0.7 * glow)
        halo.shadowOffset = .zero
        layer?.addSublayer(halo)
        line.mask.lineWidth = width
        layer?.addSublayer(line.layer)
        layer?.addSublayer(edge.layer)
        stars = (0..<4).map { index in
            let star = Astral.sparkle(size: 26, colour: index == 0 || index == 3 ? Astral.star : Astral.rose)
            star.opacity = 0.85
            layer?.addSublayer(star)
            return star
        }
        let half = Astral.gustPeriod / 2
        guard !Motion.reduced else { return }
        recurring = Recurring(every: half, after: Recurring.untilNext(half) + 1) { [weak self] in self?.run(over: 1.4) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func fit(ring: CGRect, radius: CGFloat) {
        let path = Self.outline(ring, radius)
        halo.frame = bounds
        halo.path = path
        halo.lineWidth = width
        halo.bakeGlow(shape: path, width: width)
        line.fit(bounds, path: path)
        edge.layer.frame = bounds
        edge.fit(ring, style: PanelStyle(radius: 0, filletRadius: 0))
        let onCurve = min(radius, min(ring.width, ring.height) / 2) * 0.29
        let r = ring.insetBy(dx: onCurve, dy: onCurve)
        for (star, corner) in zip(stars, [CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY),
                                          CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY)]) {
            star.position = corner
        }
    }

    override func arrived() { run(over: 0.6) }

    private func run(over duration: Double) {
        edge.play(duration: duration, length: 0.3)
        for star in stars { Astral.flash(star, delay: duration * 0.65, scale: 1.8, duration: 0.9) }
    }
}
