import AppKit
import QuartzCore
import SwiftUI

/// The Dusk theme: the evening, seen from orbit.
///
/// Lavender into peach on a plum-indigo night, rose between them — the
/// colours of its wallpaper (lwp's `dusk`), a lake under the first stars.
/// Everything kshell draws for it is the sky above that lake, taken out
/// past the atmosphere: star fields with depth, nebulae, the galaxy's band,
/// constellations, a crescent moon, meteors, and a planet's horizon with the
/// sun coming up over it.
///
/// - Menus open like a star being born: a point of light ignites in the
///   middle of where the menu will be and bursts into stardust, and the menu
///   opens out of it as a widening portal, a shockwave of light riding its
///   edge. Closing, the portal collapses back into the star, which flares and
///   goes out. Each menu is a patch of deep sky — stars on three layers
///   drifting at their own speeds, nebulae, the galaxy's band, a
///   constellation that draws itself, a crescent moon, the odd meteor — and
///   its far edge bows like a planet's horizon seen from orbit, a thin
///   atmosphere lit along it and the sun rising over it.
/// - The bar is a strip of that sky (`DuskBar.swift`): stars, a nebula band
///   warming toward the sunset end, a constellation in the middle, meteors.
///   The focused workspace is a planet with a moon in orbit, the clock
///   carries tonight's moon, and a light falls along its foot now and then.
/// - Switching workspaces goes to warp: the stars stream past behind the
///   windows and each window trails a comet's tail.
/// - The focused window has a star on each corner, a comet that runs round
///   it now and then, and a shockwave of light as focus lands on it.
/// - Stardust trails the pointer.
/// - Switching to it jumps out of hyperspace into the evening.
///
/// A theme wears it by its name or with `effects = "dusk"`.
public enum Dusk {
    public private(set) static var active = false
    /// Evening lavender: the accent.
    static var accent = NSColor(red: 0.702, green: 0.616, blue: 0.949, alpha: 1)
    /// Afterglow peach: the highlight.
    static var glow = NSColor(red: 0.957, green: 0.682, blue: 0.541, alpha: 1)
    /// Rose, between them (the theme's mid).
    static var rose = NSColor(red: 0.898, green: 0.561, blue: 0.714, alpha: 1)
    /// The ground (the theme's background, opaque).
    static var ground = NSColor(red: 0.086, green: 0.071, blue: 0.165, alpha: 1)
    /// The text colour.
    static var ink = NSColor(red: 0.89, green: 0.86, blue: 0.95, alpha: 1)
    /// Firefly gold.
    static let gold = NSColor(red: 0.922, green: 0.788, blue: 0.498, alpha: 1)
    /// Moonlight and starlight: a warm white.
    static let moon = NSColor(red: 1, green: 0.95, blue: 0.90, alpha: 1)
    /// A cool star, blue-white.
    static let ice = NSColor(red: 0.84, green: 0.88, blue: 1, alpha: 1)
    /// The plum of the sky between the night and the afterglow.
    static let plum = NSColor(red: 0.369, green: 0.247, blue: 0.471, alpha: 1)
    /// Deep indigo overhead.
    static let indigo = NSColor(red: 0.149, green: 0.114, blue: 0.290, alpha: 1)

    /// How far a menu's far edge bows, like a planet's horizon.
    static let panelLimb: CGFloat = 7
    /// How big the stars the bar's ends finish in are (horizontal radius).
    static let barSpike: CGFloat = 10.5

    /// The kit's motion: quick, the smallest bounce.
    static let snap = Animation.spring(response: 0.24, dampingFraction: 0.78)
    /// Slower, for things that rise and set.
    static let rise = Animation.spring(response: 0.45, dampingFraction: 0.82)

    /// How often a meteor falls along the bar and a comet runs round the
    /// focused window, on every display together.
    static let driftPeriod: TimeInterval = 24
    /// Dusk's gusts, on the wall clock so the bar, the menus and the window
    /// border gust together and rest together: stardust rises off them, a
    /// shimmer crosses them, a comet traces their outlines, their stars glint.
    static let gustPeriod: TimeInterval = 20

    /// Every Dusk outline's colours: lavender at the top leading corner
    /// through rose into the afterglow at the foot's trailing one.
    static var outlineColours: [NSColor] {
        [accent.withAlphaComponent(0.9), rose.withAlphaComponent(0.6), glow.withAlphaComponent(0.85)]
    }

    /// The stardust that rises off Dusk's outlines in gusts: specks of
    /// starlight and lavender, a little peach, drifting up slowly.
    static func motes(rate: Float = 2.4, velocity: CGFloat = 16, lifetime: Float = 3.6, scale: CGFloat = 0.2) -> [CAEmitterCell] {
        [(moon, Arcane.twinkle, Float(0.35)), (accent, Arcane.mote, Float(0.35)), (glow, Arcane.mote, Float(0.2)),
         (rose, Arcane.twinkle, Float(0.1))].map { colour, image, share in
            let cell = Arcane.cell(image, colour: colour, birthRate: rate * share, lifetime: lifetime,
                                   velocity: velocity, scale: image === Arcane.twinkle ? scale : scale * 0.7)
            cell.emissionRange = .pi / 6
            cell.yAcceleration = velocity * 0.15
            cell.spin = 0.3
            cell.spinRange = 0.6
            cell.scaleSpeed = -scale * 0.08
            cell.alphaSpeed = -0.9 / lifetime
            return cell
        }
    }

    public static func isDusk(_ theme: Theme) -> Bool {
        if let effects = theme.effects?.lowercased() { return effects == "dusk" }
        return theme.name?.lowercased() == "dusk"
    }

    /// Follow the theme; true when it has just been switched to.
    @discardableResult
    static func update(for theme: Theme) -> Bool {
        let was = active
        active = isDusk(theme)
        if let colour = theme.accent?.nsColor { accent = colour }
        if let colour = theme.highlight?.nsColor { glow = colour }
        if let colour = theme.mid?.nsColor { rose = colour }
        if let colour = theme.background?.nsColor { ground = colour.withAlphaComponent(1) }
        if let colour = theme.foreground?.nsColor { ink = colour }
        return active && !was
    }

    // MARK: randomness that repeats

    /// SplitMix64: the same sky for the same seed, every time.
    struct Random: RandomNumberGenerator {
        var state: UInt64
        init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> CGFloat { CGFloat(Double(next() >> 11) / Double(1 << 53)) }
        mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * unit() }
        /// Roughly normal, mean 0, deviation 1.
        mutating func gauss() -> CGFloat { (unit() + unit() + unit() + unit() - 2) * 1.7 }
    }

    // MARK: stars

    struct Star {
        /// Where, in the unit square (y up).
        var point: CGPoint
        var size: CGFloat
        var alpha: Float
        /// 0 dust, 1 a star, 2 a bright one with spikes.
        var tier: Int
        var colour: NSColor
    }

    /// A field of `count` stars over the unit square: most scattered, a third
    /// crowded into the galaxy's band running down from the top leading side
    /// to the trailing one, a few bright.
    static func starField(count: Int, seed: UInt64, band: Bool = true) -> [Star] {
        var rng = Random(seed)
        return (0..<count).map { index in
            var p: CGPoint
            if band && index % 3 == 0 {
                // along the band: from (0, 0.8) to (1, 0.3), spread across it
                let t = rng.unit()
                let across = rng.gauss() * 0.07
                p = CGPoint(x: t + across * 0.45, y: 0.8 - 0.5 * t + across)
            } else {
                p = CGPoint(x: rng.unit(), y: rng.unit())
            }
            p.x = p.x * 1.08 - 0.04
            p.y = p.y * 1.08 - 0.04
            let roll = rng.unit()
            let tier = roll > 0.95 ? 2 : roll > 0.68 ? 1 : 0
            let hue = rng.unit()
            let colour = hue < 0.16 ? glow.blended(withFraction: 0.55, of: moon)!
                : hue < 0.34 ? accent.blended(withFraction: 0.5, of: moon)!
                : hue < 0.44 ? ice : moon
            let size: CGFloat = tier == 2 ? rng.range(2.2, 3) : tier == 1 ? rng.range(1.3, 1.9) : rng.range(0.6, 1.15)
            let alpha = Float(tier == 0 ? rng.range(0.25, 0.6) : tier == 1 ? rng.range(0.5, 0.85) : rng.range(0.85, 1))
            return Star(point: p, size: size, alpha: alpha, tier: tier, colour: colour)
        }
    }

    /// A star of light: a soft dot, or for the bright ones the four-point
    /// twinkle, glowing, in `colour`.
    static func starLayer(size: CGFloat, colour: NSColor, bright: Bool) -> CALayer {
        let dot = CALayer()
        if bright {
            dot.bounds = CGRect(x: 0, y: 0, width: size * 4, height: size * 4)
            let tint = CALayer()
            tint.frame = dot.bounds
            tint.backgroundColor = colour.cgColor
            let mask = CALayer()
            mask.frame = dot.bounds
            mask.contents = Arcane.twinkle
            tint.mask = mask
            dot.addSublayer(tint)
        } else {
            dot.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            dot.cornerRadius = size / 2
            dot.backgroundColor = colour.cgColor
            dot.shadowColor = colour.cgColor
            dot.shadowRadius = size * 1.3
            dot.shadowOpacity = 0.9
            dot.shadowOffset = .zero
            dot.shadowPath = CGPath(ellipseIn: dot.bounds, transform: nil)
        }
        return dot
    }

    /// Dust: many faint stars as one path, nothing to animate.
    static func dustPath(_ stars: [Star], in bounds: CGRect) -> CGPath {
        let path = CGMutablePath()
        for star in stars where star.tier == 0 {
            let c = CGPoint(x: bounds.minX + star.point.x * bounds.width, y: bounds.minY + star.point.y * bounds.height)
            path.addEllipse(in: CGRect(x: c.x - star.size / 2, y: c.y - star.size / 2, width: star.size, height: star.size))
        }
        return path
    }

    /// A slow twinkle, forever, from the star's brightness down to `low` of
    /// it, at a gentle frame rate.
    static func twinkle(_ layer: CALayer, period: Double, low: Float, offset: Double) {
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = layer.opacity
        pulse.toValue = layer.opacity * low
        pulse.duration = period / 2
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.beginTime = CACurrentMediaTime() + offset
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        pulse.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 24, preferred: 15)
        layer.add(pulse, forKey: "twinkle")
    }

    /// One twinkle and back: for the always-on surfaces, which twinkle in
    /// gusts now and then instead of all the time (a layer animating for
    /// good keeps its window — and the blurred glass behind it — redrawing).
    static func glint(_ layer: CALayer, delay: Double = 0, scale: CGFloat = 1.8) {
        let now = CACurrentMediaTime() + delay
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [layer.opacity, min(1, layer.opacity * 1.6), layer.opacity * 0.3, layer.opacity]
        fade.keyTimes = [0, 0.25, 0.6, 1]
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = [1, scale, 0.8, 1]
        grow.keyTimes = [0, 0.25, 0.6, 1]
        let group = CAAnimationGroup()
        group.animations = [fade, grow]
        group.duration = 1.4
        group.beginTime = now
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        group.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        layer.add(group, forKey: "glint")
    }

    /// A slow drift back and forth by `by`, forever: the parallax of a layer
    /// of the sky.
    static func drift(_ layer: CALayer, by: CGSize, period: Double) {
        let move = CABasicAnimation(keyPath: "transform.translation")
        move.fromValue = NSValue(size: CGSize(width: -by.width / 2, height: -by.height / 2))
        move.toValue = NSValue(size: CGSize(width: by.width / 2, height: by.height / 2))
        move.duration = period
        move.autoreverses = true
        move.repeatCount = .infinity
        move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: 20)
        layer.add(move, forKey: "drift")
    }

    // MARK: shapes

    /// A crescent in `rect`: the disc with a slightly smaller one taken out
    /// of it toward the leading side, so the lit limb faces the trailing side
    /// and up, the way the wallpaper's moon lies.
    static func crescent(in rect: CGRect, thickness: CGFloat = 0.34) -> CGPath {
        let disc = CGPath(ellipseIn: rect, transform: nil)
        let bite = rect.insetBy(dx: rect.width * 0.04, dy: rect.height * 0.04)
            .offsetBy(dx: -rect.width * thickness, dy: rect.height * thickness * 0.45)
        return disc.subtracting(CGPath(ellipseIn: bite, transform: nil))
    }

    /// A four-point star.
    static func star(centre c: CGPoint, radius r: CGFloat, waist: CGFloat = 0.22) -> CGPath {
        let path = CGMutablePath()
        let w = r * waist
        path.move(to: CGPoint(x: c.x, y: c.y + r))
        path.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + w, y: c.y + w))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x + w, y: c.y - w))
        path.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - w, y: c.y - w))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x - w, y: c.y + w))
        path.closeSubpath()
        return path
    }

    /// A small moon: the old moon faint in its arms, the crescent lit and
    /// glowing. Its frame is `rect`.
    static func moonLayer(_ rect: CGRect) -> CALayer {
        let holder = CALayer()
        holder.frame = rect
        let local = CGRect(origin: .zero, size: rect.size)
        let halo = CAGradientLayer()
        halo.type = .radial
        halo.frame = local.insetBy(dx: -rect.width * 0.9, dy: -rect.height * 0.9)
        halo.colors = [glow.withAlphaComponent(0.22).cgColor, accent.withAlphaComponent(0.08).cgColor,
                       accent.withAlphaComponent(0).cgColor]
        halo.locations = [0, 0.4, 1]
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        holder.addSublayer(halo)
        let earthshine = CAShapeLayer()
        earthshine.frame = local
        earthshine.path = CGPath(ellipseIn: local.insetBy(dx: 0.4, dy: 0.4), transform: nil)
        earthshine.fillColor = accent.withAlphaComponent(0.18).cgColor
        holder.addSublayer(earthshine)
        let lit = CAShapeLayer()
        lit.frame = local
        lit.path = crescent(in: local)
        lit.fillColor = moon.cgColor
        lit.shadowColor = glow.cgColor
        lit.shadowRadius = rect.width * 0.45
        lit.shadowOpacity = 0.85
        lit.shadowOffset = .zero
        lit.shadowPath = lit.path
        holder.addSublayer(lit)
        return holder
    }

    /// A soft cloud of colour: a nebula.
    static func nebula(_ colour: NSColor, alpha: CGFloat) -> CAGradientLayer {
        let cloud = CAGradientLayer()
        cloud.type = .radial
        cloud.colors = [colour.withAlphaComponent(alpha).cgColor, colour.withAlphaComponent(alpha * 0.45).cgColor,
                        colour.withAlphaComponent(0).cgColor]
        cloud.locations = [0, 0.45, 1]
        cloud.startPoint = CGPoint(x: 0.5, y: 0.5)
        cloud.endPoint = CGPoint(x: 1, y: 1)
        return cloud
    }

    /// Constellations, as stars (in a unit box, y up) and the lines between
    /// them (pairs of indices).
    struct Constellation {
        var stars: [CGPoint]
        var lines: [(Int, Int)]
        /// Width over height of its box.
        var aspect: CGFloat
    }

    /// Cassiopeia, the W.
    static let cassiopeia = Constellation(
        stars: [CGPoint(x: 0, y: 0.72), CGPoint(x: 0.24, y: 0.12), CGPoint(x: 0.47, y: 0.6),
                CGPoint(x: 0.72, y: 0), CGPoint(x: 1, y: 0.5)],
        lines: [(0, 1), (1, 2), (2, 3), (3, 4)], aspect: 2.3)

    /// The Plough: the bowl and the handle.
    static let plough = Constellation(
        stars: [CGPoint(x: 0, y: 0.82), CGPoint(x: 0.2, y: 0.95), CGPoint(x: 0.38, y: 0.78), CGPoint(x: 0.53, y: 0.6),
                CGPoint(x: 0.56, y: 0.22), CGPoint(x: 0.9, y: 0.12), CGPoint(x: 1, y: 0.5)],
        lines: [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 6), (6, 3)], aspect: 2.0)

    /// Orion: shoulders, belt and feet.
    static let orion = Constellation(
        stars: [CGPoint(x: 0.12, y: 1), CGPoint(x: 0.82, y: 0.92), CGPoint(x: 0.36, y: 0.52), CGPoint(x: 0.5, y: 0.48),
                CGPoint(x: 0.64, y: 0.44), CGPoint(x: 0.2, y: 0), CGPoint(x: 0.92, y: 0.06)],
        lines: [(0, 2), (1, 4), (2, 3), (3, 4), (2, 5), (4, 6)], aspect: 0.85)

    /// A constellation drawn into `box`: its lines (one path) and its stars.
    final class ConstellationLayer {
        let layer = CALayer()
        private let lines = CAShapeLayer()
        private var stars: [CALayer] = []
        let figure: Constellation

        init(_ figure: Constellation, lineAlpha: CGFloat = 0.32, starSize: CGFloat = 1.8) {
            self.figure = figure
            lines.fillColor = nil
            lines.strokeColor = accent.withAlphaComponent(lineAlpha).cgColor
            lines.lineWidth = 0.8
            lines.lineCap = .round
            lines.lineDashPattern = [2.5, 2.5]
            layer.addSublayer(lines)
            stars = figure.stars.enumerated().map { index, _ in
                let bright = index % 3 == 1
                let star = starLayer(size: bright ? starSize * 1.1 : starSize, colour: index % 2 == 0 ? moon : ice,
                                     bright: bright)
                star.opacity = bright ? 1 : 0.85
                layer.addSublayer(star)
                return star
            }
        }

        func fit(_ box: CGRect) {
            layer.frame = box
            let local = CGRect(origin: .zero, size: box.size)
            func at(_ p: CGPoint) -> CGPoint { CGPoint(x: local.minX + p.x * local.width, y: local.minY + p.y * local.height) }
            let path = CGMutablePath()
            for (a, b) in figure.lines {
                path.move(to: at(figure.stars[a]))
                path.addLine(to: at(figure.stars[b]))
            }
            lines.frame = local
            lines.path = path
            for (star, p) in zip(stars, figure.stars) { star.position = at(p) }
        }

        /// Draw it: each star comes out, then the lines run between them.
        /// `twinkling` keeps its stars twinkling afterwards (for a menu, which
        /// is only open a moment — not for the bar).
        func draw(after delay: Double, twinkling: Bool = true) {
            guard !Motion.reduced else { return }
            let now = CACurrentMediaTime()
            for (index, star) in stars.enumerated() {
                let out = CAKeyframeAnimation(keyPath: "opacity")
                out.values = [0, 1.4 * star.opacity, star.opacity]
                out.keyTimes = [0, 0.4, 1]
                out.duration = 0.4
                out.beginTime = now + delay + Double(index) * 0.06
                out.fillMode = .backwards
                star.add(out, forKey: "out")
                if twinkling {
                    twinkle(star, period: 2.2 + Double(index % 3) * 0.7, low: 0.45, offset: delay + 0.6 + Double(index) * 0.2)
                }
            }
            let trace = CABasicAnimation(keyPath: "strokeEnd")
            trace.fromValue = 0
            trace.toValue = 1
            trace.duration = 0.7
            trace.beginTime = now + delay + 0.15
            trace.fillMode = .backwards
            trace.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.2, 1)
            lines.add(trace, forKey: "trace")
        }
    }

    // MARK: meteors

    /// A meteor falling across `host` from `from` to `to`: a bright head and a
    /// tail of starlight warming into the afterglow, gone in `duration`.
    static func meteor(in host: CALayer, from: CGPoint, to: CGPoint, length: CGFloat = 70, width: CGFloat = 1.4,
                       duration: Double = 0.7, delay: Double = 0) {
        guard !Motion.reduced else { return }
        let dx = to.x - from.x, dy = to.y - from.y
        let angle = atan2(dy, dx)
        let streak = CALayer()
        streak.bounds = CGRect(x: 0, y: 0, width: length, height: width * 4)
        streak.anchorPoint = CGPoint(x: 1, y: 0.5)
        streak.position = from
        streak.setAffineTransform(CGAffineTransform(rotationAngle: angle))
        streak.opacity = 0

        let tail = CAGradientLayer()
        tail.frame = CGRect(x: 0, y: width * 1.5, width: length, height: width)
        tail.cornerRadius = width / 2
        tail.colors = [glow.withAlphaComponent(0).cgColor, rose.withAlphaComponent(0.4).cgColor,
                       accent.withAlphaComponent(0.7).cgColor, moon.withAlphaComponent(0.95).cgColor]
        tail.locations = [0, 0.45, 0.8, 1]
        tail.startPoint = CGPoint(x: 0, y: 0.5)
        tail.endPoint = CGPoint(x: 1, y: 0.5)
        streak.addSublayer(tail)
        let head = CALayer()
        let headSize = width * 2.4
        head.frame = CGRect(x: length - headSize / 2, y: width * 2 - headSize / 2, width: headSize, height: headSize)
        head.cornerRadius = headSize / 2
        head.backgroundColor = moon.cgColor
        head.shadowColor = moon.cgColor
        head.shadowRadius = 4
        head.shadowOpacity = 1
        head.shadowOffset = .zero
        streak.addSublayer(head)
        host.addSublayer(streak)

        let begin = CACurrentMediaTime() + delay
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: from)
        move.toValue = NSValue(point: to)
        move.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.7, 1)
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, 1, 1, 0]
        show.keyTimes = [0, 0.15, 0.6, 1]
        let stretch = CAKeyframeAnimation(keyPath: "transform.scale.x")
        stretch.values = [0.2, 1, 0.6]
        stretch.keyTimes = [0, 0.4, 1]
        let group = CAAnimationGroup()
        group.animations = [move, show, stretch]
        group.duration = duration
        group.beginTime = begin
        group.fillMode = .both
        group.isRemovedOnCompletion = false
        group.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
        streak.add(group, forKey: "fall")
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + duration + 0.1) { streak.removeFromSuperlayer() }
    }

    // MARK: particles

    /// After the pointer: stardust — tiny stars of starlight, lavender and
    /// the afterglow winking out as they drift, motes of gold dust between.
    static func stardust(rate: Float, velocity: CGFloat, lifetime: Float, scale: CGFloat) -> [CAEmitterCell] {
        let stars = [(moon, Float(0.35)), (accent, Float(0.25)), (glow, Float(0.2))].map { colour, share in
            let cell = Arcane.cell(Arcane.twinkle, colour: colour, birthRate: rate * share, lifetime: lifetime,
                                   velocity: velocity, scale: scale)
            cell.emissionRange = .pi * 2
            cell.yAcceleration = velocity * 0.4
            cell.spin = 0.8
            cell.spinRange = 1.6
            cell.scaleSpeed = -scale * 0.5
            cell.alphaRange = 0.3
            cell.alphaSpeed = -1 / lifetime
            return cell
        }
        let dust = [(gold, Float(0.35)), (rose, Float(0.25))].map { colour, share in
            let cell = Arcane.cell(Arcane.mote, colour: colour, birthRate: rate * share, lifetime: lifetime * 1.3,
                                   velocity: velocity * 0.6, scale: scale * 0.5)
            cell.emissionRange = .pi * 2
            cell.yAcceleration = velocity * 0.5
            cell.spin = 0
            cell.spinRange = 0
            cell.scaleSpeed = 0
            cell.alphaSpeed = -0.8 / (lifetime * 1.3)
            return cell
        }
        return stars + dust
    }

    /// A burst of stardust: what a star throws off as it's born, or as it
    /// collapses.
    static func burstCells(rate: Float, velocity: CGFloat, lifetime: Float, scale: CGFloat) -> [CAEmitterCell] {
        [(moon, Arcane.twinkle, Float(0.3)), (accent, Arcane.twinkle, Float(0.25)), (glow, Arcane.mote, Float(0.25)),
         (rose, Arcane.mote, Float(0.2))].map { colour, image, share in
            let cell = Arcane.cell(image, colour: colour, birthRate: rate * share, lifetime: lifetime,
                                   velocity: velocity, scale: image === Arcane.twinkle ? scale : scale * 0.7)
            cell.emissionRange = .pi * 2
            cell.yAcceleration = 0
            cell.velocityRange = velocity * 0.7
            cell.alphaSpeed = -1 / lifetime
            cell.scaleSpeed = -scale * 0.6
            return cell
        }
    }

    /// A line of colours masked by a stroked path.
    final class GradientLine {
        let layer = CAGradientLayer()
        let mask = CAShapeLayer()

        init(width: CGFloat, colours: [NSColor], locations: [NSNumber]? = nil,
             start: CGPoint = CGPoint(x: 0, y: 0.5), end: CGPoint = CGPoint(x: 1, y: 0.5)) {
            layer.colors = colours.map(\.cgColor)
            layer.locations = locations
            layer.startPoint = start
            layer.endPoint = end
            mask.fillColor = nil
            mask.strokeColor = NSColor.black.cgColor
            mask.lineWidth = width
            mask.lineCap = .round
            mask.lineJoin = .round
            layer.mask = mask
        }

        func fit(_ bounds: CGRect, path: CGPath) {
            layer.frame = bounds
            mask.frame = CGRect(origin: .zero, size: bounds.size)
            mask.path = path
        }
    }
}

// MARK: - menus

/// Over a Dusk menu: a patch of deep sky.
///
/// From the back: the sky's colour, deepest at the top, warming toward the
/// foot; nebulae of the three colours; the galaxy's faint band; stars on
/// three layers — dust, stars and a few bright ones with spikes — drifting
/// at their own speeds; a constellation in the foot's trailing corner; a
/// crescent moon in the top trailing corner. Along the bowed top edge, a
/// planet's thin atmosphere, lit, and the sun coming up over it on the
/// leading side; along the foot, the last of the afterglow. A hairline
/// round it all, lavender at the top, peach at the foot.
///
/// As the panel opens the stars come out from its middle outward, behind
/// the portal's edge, the sun flares over the horizon, the atmosphere lights
/// along it either way from the sunrise, the moon rises and the
/// constellation draws itself. While it's open the stars twinkle and drift
/// and now and then a meteor falls.
final class DuskChromeView: NSView, ThemeChrome {
    /// Everything that's sky, masked to the panel.
    private let sky = CALayer()
    private let skyMask = CAShapeLayer()
    private let wash = CAGradientLayer()
    private let clouds: [CAGradientLayer] = [
        Dusk.nebula(Dusk.accent, alpha: 0.17), Dusk.nebula(Dusk.rose, alpha: 0.11), Dusk.nebula(Dusk.glow, alpha: 0.12),
    ]
    private let band = CAGradientLayer()
    private let dust = CAShapeLayer()
    private let starDeck = CALayer()
    private var starLayers: [(layer: CALayer, star: Dusk.Star)] = []
    private var field: [Dusk.Star] = []
    private let constellation = Dusk.ConstellationLayer(Dusk.cassiopeia)
    private let moon = Dusk.moonLayer(CGRect(x: 0, y: 0, width: 15, height: 15))
    /// Meteors fall here.
    private let night = CALayer()
    private let afterglow = CAGradientLayer()

    /// The planet's atmosphere along the top edge.
    private let atmosphere = Dusk.GradientLine(width: 1.6, colours: [
        Dusk.accent.withAlphaComponent(0.15), Dusk.accent.withAlphaComponent(0.75), Dusk.rose, Dusk.glow, Dusk.moon,
        Dusk.glow, Dusk.rose.withAlphaComponent(0.8), Dusk.accent.withAlphaComponent(0.6),
        Dusk.accent.withAlphaComponent(0.1),
    ], locations: [0, 0.1, 0.2, 0.25, 0.28, 0.32, 0.45, 0.75, 1])
    private let haze = CAShapeLayer()
    /// The sun coming up over it.
    private let sunrise = CALayer()
    private let sunGlow = CAGradientLayer()
    private let sunStreak = CAGradientLayer()
    private let sunStar = Dusk.starLayer(size: 4.5, colour: Dusk.moon, bright: true)
    /// Where along the top the sun comes up, 0…1.
    private static let sunAt: CGFloat = 0.28

    private let rim = Dusk.GradientLine(width: 1.1, colours: Dusk.outlineColours, locations: [0, 0.5, 1],
                                        start: CGPoint(x: 0, y: 1), end: CGPoint(x: 1, y: 0))

    // ── the dressing every Dusk outline wears (menus and the bar alike) ──
    /// The outline's glow, baked, breathing slowly.
    private let glowLine = CAShapeLayer()
    /// Inside the outline: the shimmer and the rising stardust.
    private let dress = CALayer()
    private let dressMask = CAShapeLayer()
    private let shimmer = CAGradientLayer()
    private let motes = CAEmitterLayer()
    /// A comet running round the outline, empty between passes.
    private let trace = CAShapeLayer()
    private let traceGlow = CAShapeLayer()
    /// A star on each corner (not on the bar: its ends are stars already).
    private var cornerStars: [CALayer] = []

    /// The bar's plate wears this too, without the sky of its own (the bar
    /// draws its stars behind its widgets): the outline, the breath, the
    /// gusts.
    var compact = false {
        didSet { sky.isHidden = compact; for star in cornerStars { star.isHidden = compact } }
    }

    private var fitted: CGSize = .zero
    /// The size and outline last laid out for: opening, the panel calls
    /// `fit` every frame at the same size, and none of this needs redoing.
    private var fittedFor: (CGSize, PanelStyle?)?
    private var recurring: [Recurring] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false

        skyMask.fillColor = NSColor.black.cgColor
        sky.mask = skyMask
        layer?.addSublayer(sky)

        wash.colors = [Dusk.indigo.withAlphaComponent(0.35).cgColor, Dusk.accent.withAlphaComponent(0.07).cgColor,
                       Dusk.plum.withAlphaComponent(0).cgColor, Dusk.rose.withAlphaComponent(0.05).cgColor,
                       Dusk.glow.withAlphaComponent(0.12).cgColor]
        wash.locations = [0, 0.25, 0.55, 0.85, 1]
        wash.startPoint = CGPoint(x: 0.5, y: 1)
        wash.endPoint = CGPoint(x: 0.5, y: 0)
        sky.addSublayer(wash)
        for cloud in clouds { sky.addSublayer(cloud) }

        band.colors = [Dusk.accent.withAlphaComponent(0).cgColor, Dusk.accent.withAlphaComponent(0.06).cgColor,
                       Dusk.rose.withAlphaComponent(0.05).cgColor, Dusk.accent.withAlphaComponent(0).cgColor]
        band.locations = [0.3, 0.46, 0.54, 0.7]
        band.startPoint = CGPoint(x: 0.3, y: 0)
        band.endPoint = CGPoint(x: 0.7, y: 1)
        sky.addSublayer(band)

        dust.fillColor = Dusk.moon.withAlphaComponent(0.5).cgColor
        sky.addSublayer(dust)
        sky.addSublayer(starDeck)
        sky.addSublayer(constellation.layer)
        sky.addSublayer(moon)

        afterglow.type = .radial
        afterglow.colors = [Dusk.glow.withAlphaComponent(0.2).cgColor, Dusk.rose.withAlphaComponent(0.07).cgColor,
                            Dusk.glow.withAlphaComponent(0).cgColor]
        afterglow.locations = [0, 0.45, 1]
        afterglow.startPoint = CGPoint(x: 0.5, y: 0)
        afterglow.endPoint = CGPoint(x: 1, y: 1)
        sky.addSublayer(afterglow)

        // the haze under the atmosphere: a baked glow along the limb
        haze.fillColor = nil
        haze.strokeColor = Dusk.accent.withAlphaComponent(0.25).cgColor
        haze.lineWidth = 1
        haze.shadowColor = Dusk.accent.cgColor
        haze.shadowRadius = 7
        haze.shadowOpacity = 0.9
        haze.shadowOffset = .zero
        sky.addSublayer(haze)
        sky.addSublayer(atmosphere.layer)

        sunGlow.type = .radial
        sunGlow.colors = [Dusk.moon.withAlphaComponent(0.9).cgColor, Dusk.glow.withAlphaComponent(0.55).cgColor,
                          Dusk.rose.withAlphaComponent(0.15).cgColor, Dusk.glow.withAlphaComponent(0).cgColor]
        sunGlow.locations = [0, 0.12, 0.45, 1]
        sunGlow.startPoint = CGPoint(x: 0.5, y: 0.5)
        sunGlow.endPoint = CGPoint(x: 1, y: 1)
        sunGlow.bounds = CGRect(x: 0, y: 0, width: 90, height: 46)
        sunrise.addSublayer(sunGlow)
        sunStreak.colors = [Dusk.moon.withAlphaComponent(0).cgColor, Dusk.glow.withAlphaComponent(0.6).cgColor,
                            Dusk.moon.cgColor, Dusk.glow.withAlphaComponent(0.6).cgColor,
                            Dusk.moon.withAlphaComponent(0).cgColor]
        sunStreak.locations = [0, 0.35, 0.5, 0.65, 1]
        sunStreak.startPoint = CGPoint(x: 0, y: 0.5)
        sunStreak.endPoint = CGPoint(x: 1, y: 0.5)
        sunStreak.bounds = CGRect(x: 0, y: 0, width: 190, height: 1.2)
        sunrise.addSublayer(sunStreak)
        sunrise.addSublayer(sunStar)
        sky.addSublayer(sunrise)

        sky.addSublayer(night)

        dressMask.fillColor = NSColor.black.cgColor
        dress.mask = dressMask
        shimmer.colors = [Dusk.moon.withAlphaComponent(0).cgColor, Dusk.accent.withAlphaComponent(0.08).cgColor,
                          Dusk.glow.withAlphaComponent(0.06).cgColor, Dusk.moon.withAlphaComponent(0).cgColor]
        shimmer.startPoint = CGPoint(x: 0, y: 0.3)
        shimmer.endPoint = CGPoint(x: 1, y: 0.7)
        shimmer.locations = [-0.5, -0.35, -0.2, 0]
        dress.addSublayer(shimmer)
        motes.emitterShape = .line
        motes.renderMode = .additive
        motes.emitterCells = Dusk.motes()
        motes.birthRate = 0
        dress.addSublayer(motes)
        layer?.addSublayer(dress)

        glowLine.fillColor = nil
        glowLine.strokeColor = Dusk.accent.withAlphaComponent(0.4).cgColor
        glowLine.lineWidth = 1.2
        glowLine.shadowColor = Dusk.accent.cgColor
        glowLine.shadowRadius = 7
        glowLine.shadowOpacity = 0.85
        glowLine.shadowOffset = .zero
        layer?.addSublayer(glowLine)
        layer?.addSublayer(rim.layer)

        for (shape, colour, width) in [(traceGlow, Dusk.glow, CGFloat(4)), (trace, Dusk.moon, CGFloat(1.6))] {
            shape.fillColor = nil
            shape.strokeColor = colour.withAlphaComponent(shape === trace ? 1 : 0.5).cgColor
            shape.lineWidth = width
            shape.lineCap = .round
            shape.strokeStart = 0
            shape.strokeEnd = 0
            layer?.addSublayer(shape)
        }

        cornerStars = (0..<4).map { index in
            let star = Dusk.starLayer(size: index == 0 ? 2.8 : 2.1,
                                      colour: index == 0 ? Dusk.moon : index == 3 ? Dusk.glow : Dusk.accent.blended(withFraction: 0.5, of: Dusk.moon)!,
                                      bright: true)
            star.opacity = index == 0 ? 1 : 0.8
            layer?.addSublayer(star)
            return star
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func fit(size: NSSize, style: PanelStyle?) {
        var resting = style
        resting?.iris = 1
        if let (s, st) = fittedFor, s == size, st == resting { return }
        fittedFor = (size, resting)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let bounds = CGRect(origin: .zero, size: size)
        let inner = bounds.insetBy(dx: 0.5, dy: 0.5)
        let edge = resting.map { PanelGeometry.path(in: inner, style: $0) } ?? CGPath(rect: inner, transform: nil)
        rim.fit(bounds, path: edge)
        glowLine.frame = bounds
        glowLine.path = edge
        glowLine.bakeGlow(shape: edge, width: 1.2)
        for shape in [trace, traceGlow] {
            shape.frame = bounds
            shape.path = edge
        }
        dress.frame = bounds
        dressMask.frame = bounds
        dressMask.path = edge
        shimmer.frame = bounds
        motes.frame = bounds
        motes.emitterPosition = CGPoint(x: size.width / 2, y: 2)
        motes.emitterSize = CGSize(width: size.width * 0.85, height: 1)
        let k = (resting?.radius ?? 12) * 0.32
        let bowed = resting.map { PanelGeometry.limbSize($0, w: size.width, h: size.height) } ?? 0
        let corners = [CGPoint(x: inner.minX + k, y: inner.maxY - k - bowed), CGPoint(x: inner.maxX - k, y: inner.maxY - k - bowed),
                       CGPoint(x: inner.minX + k, y: inner.minY + k), CGPoint(x: inner.maxX - k, y: inner.minY + k)]
        for (star, at) in zip(cornerStars, corners) { star.position = at }
        sky.frame = bounds
        skyMask.frame = bounds
        skyMask.path = edge
        night.frame = bounds
        if compact { return }

        // the limb: the bowed top edge, or a straight one without a bow
        let limb = resting.flatMap { PanelGeometry.limbEdge(in: inner.insetBy(dx: 0, dy: 0.6), style: $0) } ?? {
            let line = CGMutablePath()
            line.move(to: CGPoint(x: inner.minX + 10, y: inner.maxY - 0.6))
            line.addLine(to: CGPoint(x: inner.maxX - 10, y: inner.maxY - 0.6))
            return line
        }()
        atmosphere.fit(bounds, path: limb)
        haze.frame = bounds
        haze.path = limb
        haze.shadowPath = limb.copy(strokingWithWidth: 2, lineCap: .round, lineJoin: .round, miterLimit: 4)
        let crest = limb.boundingBox
        let bow = resting.map { PanelGeometry.limbSize($0, w: size.width, h: size.height) } ?? 0
        let u = Self.sunAt * 2 - 1
        sunrise.position = CGPoint(x: crest.minX + crest.width * Self.sunAt, y: crest.maxY - bow * u * u - 1)

        guard size != fitted else { return }
        fitted = size
        wash.frame = bounds
        let w = size.width, h = size.height
        clouds[0].frame = CGRect(x: -w * 0.25, y: h * 0.35, width: w * 0.95, height: h * 0.95)
        clouds[1].frame = CGRect(x: w * 0.45, y: h * 0.05, width: w * 0.75, height: h * 0.8)
        clouds[2].frame = CGRect(x: -w * 0.1, y: -h * 0.3, width: w * 0.7, height: h * 0.6)
        band.frame = bounds
        afterglow.frame = CGRect(x: w * 0.1, y: -min(40, h * 0.25), width: w * 0.8, height: min(80, h * 0.5))

        // the stars: about one to every 1,600 square points
        let count = max(18, min(120, Int(w * h / 1600)))
        field = Dusk.starField(count: count, seed: UInt64(count) &* 2654435761)
        dust.frame = bounds
        dust.path = Dusk.dustPath(field, in: bounds)
        starDeck.frame = bounds
        for item in starLayers { item.layer.removeFromSuperlayer() }
        starLayers = field.filter { $0.tier > 0 }.map { star in
            let dot = Dusk.starLayer(size: star.size, colour: star.colour, bright: star.tier == 2)
            dot.position = CGPoint(x: star.point.x * w, y: star.point.y * h)
            dot.opacity = star.alpha
            starDeck.addSublayer(dot)
            return (dot, star)
        }

        let roomy = w >= 300 && h >= 180
        constellation.layer.isHidden = !roomy
        if roomy {
            let boxH: CGFloat = 40, boxW = boxH * Dusk.cassiopeia.aspect
            constellation.fit(CGRect(x: w - boxW - 26, y: 22, width: boxW, height: boxH))
        }
        moon.isHidden = w < 220 || h < 90
        moon.position = CGPoint(x: w - 28, y: h - 24 - bow)
    }

    func powerOn() {
        guard !Motion.reduced else { return }
        // the dressing: the outline breathes, and in every gust stardust
        // rises, a shimmer crosses, a comet traces the outline and the
        // corner stars glint — once as it arrives, then on the wall clock
        glowLine.add(breathing(from: 0.45, period: 2.6).slowAmbient(), forKey: "breathe")
        shimmerOnce()
        traceOnce(after: compact ? 0.8 : 0.45)
        motes.gust(for: compact ? 3.5 : 2.5)
        let period = Dusk.gustPeriod
        recurring = [Recurring(every: period, after: Recurring.untilNext(period)) { [weak self] in self?.gust() }]
        guard !compact else { return }
        let now = CACurrentMediaTime()
        let ease = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let reach = max(1, hypot(bounds.width, bounds.height) / 2)

        // the stars come out behind the portal's edge, from the middle out
        for (index, item) in starLayers.enumerated() {
            let p = item.layer.position
            let delay = 0.05 + Double(hypot(p.x - centre.x, p.y - centre.y) / reach) * 0.24
            item.layer.removeAllAnimations()
            let out = CAKeyframeAnimation(keyPath: "opacity")
            out.values = [0, min(1, item.star.alpha * 1.6), item.star.alpha]
            out.keyTimes = [0, 0.3, 1]
            out.duration = 0.45
            out.beginTime = now + delay
            out.fillMode = .backwards
            item.layer.add(out, forKey: "out")
            if item.star.tier == 2 {
                Dusk.twinkle(item.layer, period: 1.8 + Double(index % 5) * 0.6, low: 0.3, offset: delay + 0.45)
            }
        }
        let dustIn = CABasicAnimation(keyPath: "opacity")
        dustIn.fromValue = 0
        dustIn.toValue = 1
        dustIn.duration = 0.5
        dustIn.beginTime = now + 0.05
        dustIn.fillMode = .backwards
        dust.add(dustIn, forKey: "in")

        // the sun comes up over the horizon and the atmosphere lights either
        // way from it
        let flare = CAKeyframeAnimation(keyPath: "transform.scale")
        flare.values = [0.1, 1.5, 1]
        flare.keyTimes = [0, 0.45, 1]
        flare.duration = 0.7
        flare.beginTime = now + 0.16
        flare.fillMode = .backwards
        flare.timingFunction = ease
        sunrise.add(flare, forKey: "flare")
        let shine = CAKeyframeAnimation(keyPath: "opacity")
        shine.values = [0, 1, 0.85]
        shine.keyTimes = [0, 0.4, 1]
        shine.duration = 0.7
        shine.beginTime = now + 0.16
        shine.fillMode = .backwards
        sunrise.add(shine, forKey: "shine")
        let stretch = CABasicAnimation(keyPath: "transform.scale.x")
        stretch.fromValue = 0
        stretch.toValue = 1
        stretch.duration = 0.6
        stretch.beginTime = now + 0.2
        stretch.fillMode = .backwards
        stretch.timingFunction = ease
        sunStreak.add(stretch, forKey: "stretch")

        for (key, from, to) in [("strokeStart", Self.sunAt, CGFloat(0)), ("strokeEnd", Self.sunAt, CGFloat(1))] {
            let light = CABasicAnimation(keyPath: key)
            light.fromValue = from
            light.toValue = to
            light.duration = 0.6
            light.beginTime = now + 0.18
            light.fillMode = .backwards
            light.timingFunction = ease
            atmosphere.mask.add(light, forKey: key)
            haze.add(light, forKey: key)
        }

        if !moon.isHidden {
            let up = CABasicAnimation(keyPath: "transform.translation.y")
            up.fromValue = -12
            up.toValue = 0
            up.duration = 0.8
            up.beginTime = now + 0.12
            up.fillMode = .backwards
            up.timingFunction = ease
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.5
            fade.beginTime = now + 0.12
            fade.fillMode = .backwards
            moon.add(up, forKey: "rise")
            moon.add(fade, forKey: "fade")
        }
        if !constellation.layer.isHidden { constellation.draw(after: 0.32) }

        if Double.random(in: 0..<1) < 0.55 { fallingStar(delay: 0.55) }
        recurring.append(Recurring(every: 6, after: 6) { [weak self] in
            if Double.random(in: 0..<1) < 0.5 { self?.fallingStar(delay: 0) }
        })
        // a menu open a while gusts in between the bar's too
        recurring.append(Recurring(every: period, after: Recurring.untilNext(period) + period / 2) { [weak self] in
            self?.gust()
        })
        for (index, star) in cornerStars.enumerated() {
            Dusk.glint(star, delay: 0.3 + Double(index) * 0.08, scale: 2.2)
        }
    }

    func powerOff() {
        recurring = []
        motes.birthRate = 0
    }

    /// One gust: stardust off the foot, the shimmer, the comet, the stars.
    private func gust() {
        guard window != nil else { return }
        motes.gust(for: 3.5)
        shimmerOnce()
        traceOnce(after: 0.6)
        for (index, star) in cornerStars.enumerated() where !star.isHidden {
            Dusk.glint(star, delay: 0.6 + Double(index) * 0.32)
        }
    }

    /// A band of light crossing once, in the gradient's own 0…1 space so it
    /// crosses the whole panel whatever its size.
    private func shimmerOnce() {
        let glide = CABasicAnimation(keyPath: "locations")
        glide.fromValue = [-0.5, -0.35, -0.2, 0]
        glide.toValue = [1.0, 1.15, 1.3, 1.5]
        glide.duration = 3.4
        glide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        shimmer.add(glide.ambient(), forKey: "shimmer")
    }

    /// One lap of the comet round the outline, its tail a beat behind.
    private func traceOnce(after delay: CFTimeInterval) {
        let lap: CFTimeInterval = 1.6, tail: CFTimeInterval = 0.26
        for shape in [trace, traceGlow] {
            let head = CABasicAnimation(keyPath: "strokeEnd")
            head.fromValue = 0
            head.toValue = 1
            head.duration = lap
            let follow = CABasicAnimation(keyPath: "strokeStart")
            follow.fromValue = 0
            follow.toValue = 1
            follow.beginTime = tail
            follow.duration = lap
            follow.fillMode = .backwards
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 1, 0]
            fade.keyTimes = [0, 0.12, 0.8, 1]
            fade.duration = lap + tail
            let run = CAAnimationGroup()
            run.animations = [head, follow, fade]
            run.duration = lap + tail
            run.beginTime = CACurrentMediaTime() + delay
            run.fillMode = .backwards
            run.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            run.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            shape.add(run, forKey: "trace")
        }
    }

    private func fallingStar(delay: Double) {
        let b = night.bounds
        guard b.width > 200, b.height > 80, window != nil else { return }
        let from = CGPoint(x: b.minX + CGFloat.random(in: 0.35...0.95) * b.width,
                           y: b.maxY - CGFloat.random(in: 10...min(60, b.height * 0.4)))
        let travel = CGFloat.random(in: 90...min(220, b.width * 0.5))
        let to = CGPoint(x: from.x - travel, y: from.y - travel * CGFloat.random(in: 0.3...0.6))
        Dusk.meteor(in: night, from: from, to: to, length: 64, width: 1.2, duration: 0.8, delay: delay)
    }
}

// MARK: - the frame

/// Over the frame, per display: a hairline round the opening going from
/// lavender at the top into the afterglow at its foot, a brighter stroke of
/// the colours round its top leading corner, the afterglow lying along the
/// middle of its foot, and a star on each corner, twinkling.
final class DuskFramePanel: FrameOverlayPanel {
    init(screen: NSScreen, inset: CGFloat, radius: CGFloat) {
        super.init(screen: screen)

        let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        root.wantsLayer = true
        contentView = root
        let bounds = root.bounds
        let opening = bounds.insetBy(dx: inset, dy: inset)
        let outline = CGPath(roundedRect: opening, cornerWidth: radius, cornerHeight: radius, transform: nil)

        let edge = Dusk.GradientLine(width: 1, colours: [
            Dusk.accent.withAlphaComponent(0.3), Dusk.plum.withAlphaComponent(0.35), Dusk.rose.withAlphaComponent(0.25),
            Dusk.glow.withAlphaComponent(0.35),
        ], locations: [0, 0.4, 0.8, 1], start: CGPoint(x: 0.5, y: 1), end: CGPoint(x: 0.5, y: 0))
        edge.fit(bounds, path: outline)
        root.layer?.addSublayer(edge.layer)

        let foot = CGMutablePath()
        foot.move(to: CGPoint(x: opening.minX + radius, y: opening.minY))
        foot.addLine(to: CGPoint(x: opening.maxX - radius, y: opening.minY))
        let horizon = Dusk.GradientLine(width: 1.5, colours: [
            Dusk.glow.withAlphaComponent(0), Dusk.rose.withAlphaComponent(0.5), Dusk.glow.withAlphaComponent(0.8),
            Dusk.rose.withAlphaComponent(0.5), Dusk.glow.withAlphaComponent(0),
        ], locations: [0, 0.3, 0.5, 0.7, 1])
        horizon.fit(bounds, path: foot)
        root.layer?.addSublayer(horizon.layer)

        let arm: CGFloat = 110
        let r = max(0, radius)
        let corner = CGPoint(x: opening.minX, y: opening.maxY)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: corner.x, y: corner.y - r - arm))
        path.addLine(to: CGPoint(x: corner.x, y: corner.y - r))
        if r > 0 {
            path.addArc(tangent1End: corner, tangent2End: CGPoint(x: corner.x + r, y: corner.y), radius: r)
        }
        path.addLine(to: CGPoint(x: corner.x + r + arm * 2, y: corner.y))
        let box = CGRect(x: corner.x - 2, y: corner.y - r - arm - 2, width: r + arm * 2 + 4, height: r + arm + 4)
        let mark = Dusk.GradientLine(width: 1.5, colours: [
            Dusk.accent.withAlphaComponent(0), Dusk.accent, Dusk.rose, Dusk.glow, Dusk.glow.withAlphaComponent(0),
        ], locations: [0, 0.25, 0.5, 0.7, 1], start: CGPoint(x: 0, y: 0), end: CGPoint(x: 1, y: 0.75))
        mark.fit(box, path: path.copy(using: [CGAffineTransform(translationX: -box.minX, y: -box.minY)])!)
        root.layer?.addSublayer(mark.layer)

        // a star on each corner, on the curve
        let k = r * 0.29
        let corners = [CGPoint(x: opening.minX + k, y: opening.maxY - k), CGPoint(x: opening.maxX - k, y: opening.maxY - k),
                       CGPoint(x: opening.minX + k, y: opening.minY + k), CGPoint(x: opening.maxX - k, y: opening.minY + k)]
        for (index, point) in corners.enumerated() {
            let star = Dusk.starLayer(size: index == 0 ? 3 : 2.2, colour: index < 2 ? Dusk.moon : Dusk.glow, bright: true)
            star.position = point
            star.opacity = index == 0 ? 1 : 0.75
            root.layer?.addSublayer(star)
        }
    }
}

// MARK: - the focused window

/// Dusk round the focused window: a hairline going from lavender at the top
/// through rose into the afterglow at the foot, a low glow, and a star on
/// each corner, twinkling. Focus landing on a window sends a shockwave of
/// light out from it and flares the stars; once every `driftPeriod` a comet
/// runs once round it, a beat after the meteor along the bar.
///
/// Its layers are the size of the window, so nothing here moves every frame
/// for good: the stars are small, twinkle at a gentle rate, and the rest
/// only plays now and then.
final class DuskFocusChrome: FocusChrome {
    private let edge = CAShapeLayer()
    private let halo = CAShapeLayer()
    /// Stardust lifting off the window's top edge in gusts.
    private let motes = CAEmitterLayer()
    /// Stardust thrown off the outline as focus lands.
    private let burst = CAEmitterLayer()
    private let line = CAGradientLayer()
    private let lineMask = CAShapeLayer()
    private let shock = CAShapeLayer()
    private let shockWarm = CAShapeLayer()
    private var stars: [CALayer] = []
    private let tail = CAShapeLayer()
    private let comet = CAShapeLayer()
    private var recurring: [Recurring] = []

    override init(config: WindowBorderConfig) {
        super.init(config: config)

        edge.fillColor = nil
        edge.strokeColor = Dusk.accent.withAlphaComponent(0.2).cgColor
        layer?.addSublayer(edge)

        halo.fillColor = nil
        halo.strokeColor = nil
        halo.shadowColor = Dusk.accent.cgColor
        halo.shadowRadius = 4 + 4 * CGFloat(min(glow, 2))
        halo.shadowOpacity = 0.5 * min(1.5, glow)
        halo.shadowOffset = .zero
        if !Motion.reduced { halo.add(breathing(from: 0.4, period: 3).slowAmbient(), forKey: "breathe") }
        layer?.addSublayer(halo)

        motes.emitterShape = .line
        motes.renderMode = .additive
        motes.emitterCells = Dusk.motes(rate: 2.2, velocity: 12, lifetime: 2.6, scale: 0.18)
        motes.birthRate = 0
        layer?.addSublayer(motes)
        burst.emitterShape = .rectangle
        burst.emitterMode = .outline
        burst.renderMode = .additive
        burst.birthRate = 0
        burst.emitterCells = Dusk.burstCells(rate: 22, velocity: 45, lifetime: 0.9, scale: 0.26)
        layer?.addSublayer(burst)

        // the shockwave as focus lands: two baked glows, scaled out
        for (shape, colour) in [(shock, Dusk.accent), (shockWarm, Dusk.glow)] {
            shape.fillColor = nil
            shape.strokeColor = colour.withAlphaComponent(0.8).cgColor
            shape.shadowColor = colour.cgColor
            shape.shadowRadius = 10
            shape.shadowOpacity = 0.9 * min(1, glow)
            shape.shadowOffset = .zero
            shape.opacity = 0
            layer?.addSublayer(shape)
        }

        line.colors = Dusk.outlineColours.map(\.cgColor)
        line.locations = [0, 0.5, 1]
        line.startPoint = CGPoint(x: 0, y: 1)
        line.endPoint = CGPoint(x: 1, y: 0)
        lineMask.fillColor = nil
        lineMask.strokeColor = NSColor.black.cgColor
        lineMask.lineCap = .round
        line.mask = lineMask
        layer?.addSublayer(line)

        for (shape, colour) in [(tail, Dusk.accent), (comet, Dusk.moon)] {
            shape.fillColor = nil
            shape.strokeColor = colour.cgColor
            shape.lineCap = .round
            shape.lineJoin = .round
            shape.strokeStart = 0
            shape.strokeEnd = 0
            shape.opacity = 0
            layer?.addSublayer(shape)
        }
        comet.shadowColor = Dusk.moon.cgColor
        comet.shadowRadius = 4
        comet.shadowOpacity = 1
        comet.shadowOffset = .zero

        stars = (0..<4).map { index in
            let star = Dusk.starLayer(size: index == 0 ? 3.2 : 2.4, colour: index == 3 ? Dusk.glow : Dusk.moon, bright: true)
            star.opacity = index == 0 ? 1 : 0.8
            layer?.addSublayer(star)
            return star
        }

        // In step with the bar's and the menus' gusts, so every display
        // rests between them: stardust, the stars glinting, the colours
        // drifting round; the comet every half gust.
        let period = Dusk.gustPeriod
        recurring = [
            motes.gusting(every: period, for: 3.5),
            Recurring(every: period, after: Recurring.untilNext(period) + 0.2) { [weak self] in self?.gust() },
            Recurring(every: period / 2, after: Recurring.untilNext(period / 2) + 0.9) { [weak self] in self?.orbit() },
        ]
    }

    private func gust() {
        guard !Motion.reduced else { return }
        for (index, star) in stars.enumerated() {
            Dusk.glint(star, delay: Double(index) * 0.35, scale: 2)
        }
        let drift = CABasicAnimation(keyPath: "locations")
        drift.fromValue = [0, 0.5, 1]
        drift.toValue = [0, 0.2, 1]
        drift.duration = 3.5
        drift.autoreverses = true
        drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        line.add(drift.ambient(), forKey: "drift")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func fit(ring: CGRect, radius: CGFloat) {
        let path = Self.outline(ring, radius)
        edge.frame = bounds
        edge.path = path
        edge.lineWidth = max(1, width * 0.75)
        halo.frame = bounds
        halo.bakeGlow(shape: path, width: width)
        line.frame = bounds
        lineMask.frame = bounds
        lineMask.path = path
        lineMask.lineWidth = width
        for shape in [shock, shockWarm] {
            shape.frame = bounds
            shape.path = path
            shape.lineWidth = width
            shape.bakeGlow(shape: path, width: width + 1)
        }

        let r = min(radius, min(ring.width, ring.height) / 2)
        let k = r * 0.29
        let corners = [CGPoint(x: ring.minX + k, y: ring.maxY - k), CGPoint(x: ring.maxX - k, y: ring.maxY - k),
                       CGPoint(x: ring.minX + k, y: ring.minY + k), CGPoint(x: ring.maxX - k, y: ring.minY + k)]
        for (star, point) in zip(stars, corners) { star.position = point }

        // the comet's way round: clockwise from the top leading corner
        let way = CGMutablePath()
        way.move(to: CGPoint(x: ring.minX + r, y: ring.maxY))
        way.addArc(tangent1End: CGPoint(x: ring.maxX, y: ring.maxY), tangent2End: CGPoint(x: ring.maxX, y: ring.minY), radius: r)
        way.addArc(tangent1End: CGPoint(x: ring.maxX, y: ring.minY), tangent2End: CGPoint(x: ring.minX, y: ring.minY), radius: r)
        way.addArc(tangent1End: CGPoint(x: ring.minX, y: ring.minY), tangent2End: CGPoint(x: ring.minX, y: ring.maxY), radius: r)
        way.addArc(tangent1End: CGPoint(x: ring.minX, y: ring.maxY), tangent2End: CGPoint(x: ring.maxX, y: ring.maxY), radius: r)
        way.closeSubpath()
        for shape in [tail, comet] {
            shape.frame = bounds
            shape.path = way
        }
        tail.lineWidth = width + 2.5
        comet.lineWidth = width + 0.6
        motes.frame = bounds
        motes.emitterPosition = CGPoint(x: ring.midX, y: ring.maxY + 1)
        motes.emitterSize = CGSize(width: ring.width * 0.9, height: 1)
        burst.frame = bounds
        burst.emitterPosition = CGPoint(x: ring.midX, y: ring.midY)
        burst.emitterSize = ring.size
    }

    /// The comet, once round, slowly, its tail behind it.
    private func orbit() {
        guard !Motion.reduced, bounds.width > 60 else { return }
        let duration = 3.8
        let ease = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.35, 1)
        for (shape, length, peak) in [(tail, CGFloat(0.16), Float(0.3)), (comet, CGFloat(0.05), Float(0.95))] {
            let start = CAKeyframeAnimation(keyPath: "strokeStart")
            start.values = [0, 1 - length]
            let end = CAKeyframeAnimation(keyPath: "strokeEnd")
            end.values = [length, 1]
            let show = CAKeyframeAnimation(keyPath: "opacity")
            show.values = [0, peak, peak, 0]
            show.keyTimes = [0, 0.12, 0.8, 1]
            let group = CAAnimationGroup()
            group.animations = [start, end, show]
            group.duration = duration
            group.timingFunction = ease
            group.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            shape.add(group, forKey: "orbit")
        }
    }

    override func arrived() {
        guard !Motion.reduced else { return }
        Arcane.burst(burst, strength: 1, for: 0.18)
        orbit()
        // a shockwave out from the window, lavender then the afterglow
        for (index, shape) in [shock, shockWarm].enumerated() {
            let out = CABasicAnimation(keyPath: "transform.scale")
            let grow = min(0.06, 40 / max(bounds.width, bounds.height))
            out.fromValue = 1
            out.toValue = 1 + grow * (index == 0 ? 1 : 0.6)
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 0.9, 0]
            fade.keyTimes = [0, 0.15, 1]
            let group = CAAnimationGroup()
            group.animations = [out, fade]
            group.duration = 0.55 + Double(index) * 0.15
            group.beginTime = CACurrentMediaTime() + Double(index) * 0.05
            group.timingFunction = CAMediaTimingFunction(controlPoints: 0.15, 0.8, 0.3, 1)
            shape.add(group, forKey: "shock")
        }
        // the stars flare in turn
        for (index, star) in stars.enumerated() {
            let flare = CAKeyframeAnimation(keyPath: "transform.scale")
            flare.values = [1, 2.2, 1]
            flare.keyTimes = [0, 0.3, 1]
            flare.duration = 0.5
            flare.beginTime = CACurrentMediaTime() + Double(index) * 0.05
            star.add(flare, forKey: "flare")
        }
    }
}

// MARK: - switching in

/// Switching to Dusk jumps out of hyperspace into the evening.
///
/// The screen darkens and the stars stream out from its middle, faster and
/// longer, until the jump ends in a flash; then the evening is there —
/// nebulae blooming in its three colours, the stars coming out, the moon
/// rising, the afterglow lying along the horizon and a meteor falling — and
/// it all lifts off the wallpaper. About two and a half seconds.
/// `kshell trigger dusk_fall` plays it again.
enum DuskFall {
    private static var panels: [NSPanel] = []

    static func play() {
        guard panels.isEmpty, !Motion.reduced else { return }
        let total = 2.6
        panels = NSScreen.screens.map { screen in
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
            panel.contentView = root
            stage(root.layer!, bounds: root.bounds, total: total)
            panel.orderFrontRegardless()
            return panel
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + total + 0.1) {
            for panel in panels { panel.orderOut(nil) }
            panels.removeAll()
        }
    }

    private static func stage(_ root: CALayer, bounds: CGRect, total: Double) {
        let now = CACurrentMediaTime()
        func animate(_ layer: CALayer, _ key: String, values: [Any], times: [NSNumber], duration: Double,
                     delay: Double = 0, into parent: CALayer? = nil) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values
            a.keyTimes = times
            a.duration = duration
            a.beginTime = now + delay
            a.fillMode = .both
            a.isRemovedOnCompletion = false
            a.calculationMode = .cubic
            if layer.superlayer == nil { (parent ?? root).addSublayer(layer) }
            layer.add(a, forKey: key)
        }
        var rng = SystemRandomNumberGenerator()
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let far = hypot(bounds.width, bounds.height) / 2
        let warp = 0.95

        // the dark of space, then the evening's colours through it
        let veil = CAGradientLayer()
        veil.frame = bounds
        veil.colors = [Dusk.ground.withAlphaComponent(0.8).cgColor, Dusk.indigo.withAlphaComponent(0.66).cgColor,
                       Dusk.plum.withAlphaComponent(0.5).cgColor, Dusk.rose.withAlphaComponent(0.32).cgColor,
                       Dusk.glow.withAlphaComponent(0.4).cgColor, Dusk.ground.withAlphaComponent(0.55).cgColor]
        veil.locations = [0, 0.3, 0.55, 0.72, 0.8, 1]
        veil.startPoint = CGPoint(x: 0.5, y: 1)
        veil.endPoint = CGPoint(x: 0.5, y: 0)
        veil.opacity = 0
        animate(veil, "opacity", values: [0, 1, 1, 0], times: [0, 0.12, 0.62, 1], duration: total)

        // hyperspace: streaks out from the middle, faster and longer
        let streaks = CALayer()
        streaks.frame = bounds
        root.addSublayer(streaks)
        for index in 0..<240 {
            let angle = CGFloat.random(in: 0..<(2 * .pi), using: &rng)
            let start = CGFloat.random(in: 0.02...0.35, using: &rng) * far
            let colour = index % 4 == 0 ? Dusk.glow : index % 3 == 0 ? Dusk.accent : index % 5 == 0 ? Dusk.rose : Dusk.moon
            let width = CGFloat.random(in: 1.2...2.8, using: &rng)
            let streak = CAGradientLayer()
            streak.bounds = CGRect(x: 0, y: 0, width: 200, height: width)
            streak.anchorPoint = CGPoint(x: 1, y: 0.5)
            streak.colors = [colour.withAlphaComponent(0).cgColor, colour.withAlphaComponent(0.8).cgColor,
                             Dusk.moon.cgColor]
            streak.locations = [0, 0.8, 1]
            streak.startPoint = CGPoint(x: 0, y: 0.5)
            streak.endPoint = CGPoint(x: 1, y: 0.5)
            streak.cornerRadius = width / 2
            let from = CGPoint(x: centre.x + cos(angle) * start, y: centre.y + sin(angle) * start)
            let to = CGPoint(x: centre.x + cos(angle) * far * 1.25, y: centre.y + sin(angle) * far * 1.25)
            streak.position = from
            streak.setAffineTransform(CGAffineTransform(rotationAngle: angle))
            streak.opacity = 0
            streaks.addSublayer(streak)
            let delay = Double.random(in: 0...0.55, using: &rng)
            let length = Double.random(in: 0.3...0.5, using: &rng)
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = NSValue(point: from)
            move.toValue = NSValue(point: to)
            move.timingFunction = CAMediaTimingFunction(controlPoints: 0.6, 0, 0.9, 0.6)
            let stretch = CABasicAnimation(keyPath: "transform.scale.x")
            stretch.fromValue = 0.05
            stretch.toValue = 1.6
            stretch.timingFunction = move.timingFunction
            let show = CAKeyframeAnimation(keyPath: "opacity")
            show.values = [0, 1, 1, 0]
            show.keyTimes = [0, 0.2, 0.8, 1]
            let group = CAAnimationGroup()
            group.animations = [move, stretch, show]
            group.duration = length
            group.beginTime = now + delay
            group.fillMode = .both
            group.isRemovedOnCompletion = false
            group.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            streak.add(group, forKey: "warp")
        }

        // the jump ends in a flash
        let flash = CAGradientLayer()
        flash.type = .radial
        flash.bounds = CGRect(x: 0, y: 0, width: far * 2, height: far * 2)
        flash.position = centre
        flash.colors = [Dusk.moon.withAlphaComponent(0.95).cgColor, Dusk.accent.withAlphaComponent(0.55).cgColor,
                        Dusk.rose.withAlphaComponent(0.2).cgColor, Dusk.glow.withAlphaComponent(0).cgColor]
        flash.locations = [0, 0.15, 0.45, 1]
        flash.startPoint = CGPoint(x: 0.5, y: 0.5)
        flash.endPoint = CGPoint(x: 1, y: 1)
        flash.opacity = 0
        animate(flash, "opacity", values: [0, 0.85, 0], times: [0, 0.2, 1], duration: 0.55, delay: warp - 0.12)
        animate(flash, "transform.scale", values: [0.05, 0.7, 1.3], times: [0, 0.3, 1], duration: 0.55, delay: warp - 0.12)

        // the evening: nebulae blooming in its three colours
        for (index, (colour, place, size)) in [
            (Dusk.accent, CGPoint(x: 0.25, y: 0.7), CGFloat(0.9)), (Dusk.rose, CGPoint(x: 0.72, y: 0.55), CGFloat(0.75)),
            (Dusk.glow, CGPoint(x: 0.5, y: 0.15), CGFloat(0.8)),
        ].enumerated() {
            let cloud = Dusk.nebula(colour, alpha: 0.34)
            let side = max(bounds.width, bounds.height) * size
            cloud.bounds = CGRect(x: 0, y: 0, width: side, height: side * 0.7)
            cloud.position = CGPoint(x: bounds.width * place.x, y: bounds.height * place.y)
            cloud.opacity = 0
            let delay = warp - 0.05 + Double(index) * 0.08
            animate(cloud, "opacity", values: [0, 1, 0.8, 0], times: [0, 0.25, 0.6, 1], duration: total - delay, delay: delay)
            animate(cloud, "transform.scale", values: [0.6, 1.1], times: [0, 1], duration: total - delay, delay: delay)
        }

        // the afterglow on the horizon, a fifth of the way up
        let horizonY = bounds.height * 0.2
        let line = Dusk.GradientLine(width: 2, colours: [
            Dusk.glow.withAlphaComponent(0), Dusk.rose, Dusk.moon, Dusk.rose, Dusk.glow.withAlphaComponent(0),
        ], locations: [0, 0.3, 0.5, 0.7, 1])
        let linePath = CGMutablePath()
        linePath.move(to: CGPoint(x: 0, y: 2))
        linePath.addLine(to: CGPoint(x: bounds.width, y: 2))
        line.fit(CGRect(x: 0, y: horizonY - 2, width: bounds.width, height: 4), path: linePath)
        line.layer.opacity = 0
        animate(line.layer, "opacity", values: [0, 1, 0.8, 0], times: [0, 0.15, 0.55, 1], duration: total - warp,
                delay: warp)
        animate(line.layer, "transform.scale.x", values: [0.02, 1, 1], times: [0, 0.35, 1], duration: total - warp,
                delay: warp)

        // the moon rises in the upper trailing sky
        let moonSize = min(70, bounds.height * 0.075)
        let moon = Dusk.moonLayer(CGRect(x: bounds.width * 0.76, y: bounds.height * 0.7, width: moonSize,
                                         height: moonSize))
        moon.opacity = 0
        animate(moon, "opacity", values: [0, 1, 1, 0], times: [0, 0.3, 0.75, 1], duration: total - warp, delay: warp)
        animate(moon, "transform.translation.y", values: [-moonSize * 1.2, 0, 0], times: [0, 0.6, 1],
                duration: total - warp, delay: warp)

        // the stars come out over the whole sky, a few at a time
        for index in 0..<70 {
            let bright = index % 7 == 0
            let size: CGFloat = bright ? 2.6 : CGFloat.random(in: 1...2.1, using: &rng)
            let colour = index % 5 == 0 ? Dusk.glow.blended(withFraction: 0.5, of: Dusk.moon)!
                : index % 3 == 0 ? Dusk.accent.blended(withFraction: 0.6, of: Dusk.moon)! : Dusk.moon
            let star = Dusk.starLayer(size: size, colour: colour, bright: bright)
            star.position = CGPoint(x: CGFloat.random(in: 0...bounds.width, using: &rng),
                                    y: bounds.height * CGFloat.random(in: 0.3...0.98, using: &rng))
            star.opacity = 0
            let delay = warp + Double.random(in: 0...0.6, using: &rng)
            let peak = Float.random(in: 0.55...1, using: &rng)
            animate(star, "opacity", values: [0, peak, peak * 0.5, peak, 0], times: [0, 0.2, 0.45, 0.65, 1],
                    duration: total - delay, delay: delay)
        }

        // and a meteor falls across the upper sky
        let from = CGPoint(x: bounds.width * CGFloat.random(in: 0.55...0.8, using: &rng), y: bounds.height * 0.9)
        Dusk.meteor(in: root, from: from, to: CGPoint(x: from.x - bounds.width * 0.28, y: from.y - bounds.height * 0.2),
                    length: min(280, bounds.width * 0.17), width: 2, duration: 0.9, delay: warp + 0.5)
    }
}
