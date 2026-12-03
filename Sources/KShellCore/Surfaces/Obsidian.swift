import AppKit
import QuartzCore
import SwiftUI

/// The Obsidian theme: volcanic glass, polished.
///
/// Near-black with a faint violet-grey sheen, cold white where light catches
/// an edge, and one warm colour kept back for the heat inside the stone:
/// ember orange. Panels are knapped glass — every free corner broken away in
/// a curved conchoidal scoop, the big corner's with flake scars running on
/// and ripple rings sunk into the glass beside it. Light is the motion: a
/// glint slides along a panel's edge now and then, along the frame and the
/// bar together on the wall clock. Panels crack into being from their big
/// corner and the cracks fuse shut with heat; they leave by cleaving, chips
/// flying. Switching to the theme cracks the whole screen like a struck pane,
/// and the cracks glow, fuse and polish away into smooth glass.
///
/// The always-on pieces (frame, bar) catch the light together, on
/// `glintPeriod`, and are still in between, so the displays rest.
public enum Obsidian {
    public private(set) static var active = false
    /// The sheen: violet-grey, the colour polished black glass reflects (the
    /// theme's accent).
    static var sheen = NSColor(red: 0.67, green: 0.64, blue: 0.79, alpha: 1)
    /// A glint: cold white (the highlight).
    static var glint = NSColor(red: 0.95, green: 0.95, blue: 0.98, alpha: 1)
    /// The heat in the stone (the theme's `mid`).
    static var ember = NSColor(red: 1, green: 0.42, blue: 0.17, alpha: 1)
    /// The glass itself (the theme's background, opaque).
    static var glass = NSColor(red: 0.02, green: 0.02, blue: 0.024, alpha: 1)

    /// The sheen as a black surface gives it back: deep and dim.
    static var deep: NSColor { sheen.blended(withFraction: 0.7, of: .black) ?? sheen }

    /// How big a resting panel's knapped corners are (see
    /// `PanelStyle.fracture`).
    static let panelFracture: CGFloat = 12
    /// How often the light comes round; shared so every display rests at once.
    static let glintPeriod: TimeInterval = 24

    public static func isObsidian(_ theme: Theme) -> Bool {
        theme.effects == "obsidian" || theme.name?.lowercased() == "obsidian"
    }

    /// Follow the theme; true when it has just been switched to.
    @discardableResult
    static func update(for theme: Theme) -> Bool {
        let was = active
        active = isObsidian(theme)
        if let colour = theme.accent?.nsColor { sheen = colour }
        if let colour = theme.highlight?.nsColor { glint = colour }
        if let colour = theme.mid?.nsColor { ember = colour }
        if let colour = theme.background?.nsColor { glass = colour.withAlphaComponent(1) }
        return active && !was
    }

    // MARK: cracks

    /// A crack in glass: long straight runs with sharp small turns, from `a`
    /// heading `angle`, for `length` — stopping at `bounds`' edge if given.
    static func crack(from a: CGPoint, angle: CGFloat, length: CGFloat, dice: inout Tempest.Dice,
                      step: CGFloat = 26, within bounds: CGRect? = nil) -> [CGPoint] {
        var points = [a]
        var heading = angle
        var travelled: CGFloat = 0
        var p = a
        while travelled < length {
            let run = min(length - travelled, step * (0.5 + dice.next()))
            heading += (dice.next() - 0.5) * 0.42
            var q = CGPoint(x: p.x + cos(heading) * run, y: p.y + sin(heading) * run)
            if let bounds, !bounds.contains(q) {
                // run on to the edge and stop there
                q = CGPoint(x: min(bounds.maxX, max(bounds.minX, q.x)), y: min(bounds.maxY, max(bounds.minY, q.y)))
                points.append(q)
                break
            }
            points.append(q)
            p = q
            travelled += run
        }
        return points
    }

    /// The point `distance` along a run of points.
    static func point(along points: [CGPoint], at distance: CGFloat) -> CGPoint {
        guard var last = points.first else { return .zero }
        var left = distance
        for p in points.dropFirst() {
            let length = hypot(p.x - last.x, p.y - last.y)
            if left <= length, length > 0 {
                let t = left / length
                return CGPoint(x: last.x + (p.x - last.x) * t, y: last.y + (p.y - last.y) * t)
            }
            left -= length
            last = p
        }
        return last
    }

    /// A struck pane: cracks running out from `centre` like spokes, with a
    /// few branches, and rings of shorter cracks joining them near the
    /// impact. Two paths, so the rings can follow the spokes.
    static func web(at centre: CGPoint, reach: CGFloat, seed: Int, spokes: Int = 11, rings: Int = 3,
                    within bounds: CGRect? = nil) -> (spokes: CGPath, rings: CGPath) {
        var dice = Tempest.Dice(seed)
        let spokePath = CGMutablePath()
        let ringPath = CGMutablePath()
        var runs: [[CGPoint]] = []
        for i in 0..<spokes {
            let angle = CGFloat(i) / CGFloat(spokes) * 2 * .pi + (dice.next() - 0.5) * 0.35
            let run = crack(from: centre, angle: angle, length: reach * (0.65 + 0.5 * dice.next()), dice: &dice,
                            step: max(18, reach * 0.05), within: bounds)
            runs.append(run)
            spokePath.addLines(between: run)
            // a branch off some of them
            if dice.next() < 0.55, run.count > 4 {
                let from = run[2 + Int(dice.next() * CGFloat(run.count - 3))]
                let turn = (dice.next() > 0.5 ? 1 : -1) * (0.35 + 0.4 * dice.next())
                let branch = crack(from: from, angle: angle + turn, length: reach * (0.12 + 0.2 * dice.next()),
                                   dice: &dice, step: max(14, reach * 0.035), within: bounds)
                spokePath.addLines(between: branch)
            }
        }
        for k in 0..<rings {
            let radius = reach * [0.07, 0.16, 0.3, 0.46][min(k, 3)]
            for i in 0..<runs.count where dice.next() > 0.18 {
                let a = point(along: runs[i], at: radius * (0.85 + 0.3 * dice.next()))
                let b = point(along: runs[(i + 1) % runs.count], at: radius * (0.85 + 0.3 * dice.next()))
                let mid = CGPoint(x: (a.x + b.x) / 2 + (dice.next() - 0.5) * radius * 0.12,
                                  y: (a.y + b.y) / 2 + (dice.next() - 0.5) * radius * 0.12)
                ringPath.addLines(between: [a, mid, b])
            }
        }
        return (spokePath, ringPath)
    }

    /// Cracks across a panel of `size` from a point near its big corner (top
    /// leading, as a floating panel's is): a small web at the impact and a
    /// few long cracks running on across the glass. In the panel's space.
    static func panelCracks(size: CGSize, seed: Int) -> CGPath {
        var dice = Tempest.Dice(seed)
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3)
        let impact = CGPoint(x: size.width * (0.1 + 0.08 * dice.next()), y: size.height * (0.86 - 0.08 * dice.next()))
        let reach = hypot(size.width, size.height)
        let path = CGMutablePath()
        // the long cracks fan out into the panel: right, down and between
        let count = 5
        for i in 0..<count {
            let angle = 0.25 - CGFloat(i) / CGFloat(count - 1) * 1.95 + (dice.next() - 0.5) * 0.2
            let run = crack(from: impact, angle: angle, length: reach * (0.45 + 0.5 * dice.next()), dice: &dice,
                            step: 30, within: bounds)
            path.addLines(between: run)
            if dice.next() < 0.6, run.count > 3 {
                let from = run[1 + Int(dice.next() * CGFloat(run.count - 2))]
                let branch = crack(from: from, angle: angle + (dice.next() - 0.5) * 1.4, length: reach * 0.15,
                                   dice: &dice, step: 18, within: bounds)
                path.addLines(between: branch)
            }
        }
        // and a short way back toward the corner, where it was struck
        for angle in [CGFloat.pi * 0.62, .pi * 0.95] {
            path.addLines(between: crack(from: impact, angle: angle, length: reach * 0.08, dice: &dice, step: 10,
                                         within: bounds))
        }
        // a ring round the impact
        let web = Self.web(at: impact, reach: min(size.width, size.height) * 0.4, seed: seed &* 7, spokes: 7,
                           rings: 2, within: bounds)
        path.addPath(web.rings)
        return path
    }

    // MARK: images

    private static func image(_ width: CGFloat, _ height: CGFloat, draw: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(
            data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        draw(ctx)
        return ctx.makeImage()!
    }

    /// A glint's star: a hard white heart, a long thin ray across and a short
    /// one up and down — the way light flares off a polished edge.
    static let star: CGImage = image(64, 64) { ctx in
        let c = CGPoint(x: 32, y: 32)
        let heart = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [NSColor.white.cgColor, NSColor.white.withAlphaComponent(0.25).cgColor,
                                        NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
                               locations: [0, 0.2, 1])!
        ctx.drawRadialGradient(heart, startCenter: c, startRadius: 0, endCenter: c, endRadius: 14, options: [])
        ctx.setFillColor(NSColor.white.cgColor)
        for (long, thin, horizontal) in [(CGFloat(32), CGFloat(1.1), true), (CGFloat(15), CGFloat(0.9), false)] {
            ctx.beginPath()
            if horizontal {
                ctx.move(to: CGPoint(x: c.x - long, y: c.y))
                ctx.addLine(to: CGPoint(x: c.x, y: c.y + thin))
                ctx.addLine(to: CGPoint(x: c.x + long, y: c.y))
                ctx.addLine(to: CGPoint(x: c.x, y: c.y - thin))
            } else {
                ctx.move(to: CGPoint(x: c.x, y: c.y - long))
                ctx.addLine(to: CGPoint(x: c.x + thin, y: c.y))
                ctx.addLine(to: CGPoint(x: c.x, y: c.y + long))
                ctx.addLine(to: CGPoint(x: c.x - thin, y: c.y))
            }
            ctx.closePath()
            ctx.fillPath()
        }
    }

    /// A chip of glass: a sliver, faint through its body, bright along its
    /// edges where the light catches them.
    static let chip: CGImage = image(20, 20) { ctx in
        let shard = [CGPoint(x: 3, y: 9), CGPoint(x: 11, y: 18), CGPoint(x: 17, y: 12), CGPoint(x: 14, y: 3), CGPoint(x: 7, y: 2)]
        ctx.beginPath()
        ctx.addLines(between: shard)
        ctx.closePath()
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.22).cgColor)
        ctx.fillPath()
        ctx.beginPath()
        ctx.addLines(between: shard)
        ctx.closePath()
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.1)
        ctx.setLineJoin(.miter)
        ctx.strokePath()
        // a facet line across it
        ctx.move(to: CGPoint(x: 7, y: 2))
        ctx.addLine(to: CGPoint(x: 11, y: 18))
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.6).cgColor)
        ctx.setLineWidth(0.6)
        ctx.strokePath()
    }

    /// A splinter: long and needle-thin.
    static let splinter: CGImage = image(24, 6) { ctx in
        ctx.beginPath()
        ctx.addLines(between: [CGPoint(x: 1, y: 3), CGPoint(x: 9, y: 5.2), CGPoint(x: 23, y: 3), CGPoint(x: 8, y: 1)])
        ctx.closePath()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
    }

    // MARK: particles

    /// Chips of glass flying off: tumbling, falling, catching the light as
    /// they turn.
    static func chips(rate: Float, velocity: CGFloat, lifetime: Float, scale: CGFloat) -> [CAEmitterCell] {
        [(chip, glint, Float(1)), (chip, sheen, Float(0.7)), (splinter, glint, Float(0.5))].map { image, colour, share in
            let cell = Arcane.cell(image, colour: colour, birthRate: rate * share, lifetime: lifetime,
                                   velocity: velocity, scale: scale)
            cell.emissionRange = .pi * 2
            cell.yAcceleration = -velocity * 1.4
            cell.spin = 4
            cell.spinRange = 10
            cell.scaleRange = scale * 0.7
            cell.scaleSpeed = 0
            cell.alphaRange = 0.4
            return cell
        }
    }

    /// Embers: soft orange specks lifting off something hot, dimming as they
    /// go.
    static func embers(rate: Float, velocity: CGFloat, lifetime: Float, scale: CGFloat) -> [CAEmitterCell] {
        let hot = ember.blended(withFraction: 0.35, of: .white) ?? ember
        return [(ember, Float(1)), (hot, Float(0.35))].map { colour, share in
            let cell = Arcane.cell(Arcane.mote, colour: colour, birthRate: rate * share, lifetime: lifetime,
                                   velocity: velocity, scale: scale)
            cell.emissionLongitude = .pi / 2
            cell.emissionRange = .pi / 6
            cell.yAcceleration = velocity * 0.3
            cell.xAcceleration = 0
            cell.spin = 0
            cell.spinRange = 0
            return cell
        }
    }

    /// Three layers for a crack: a sheen glow, a cold white core, and the
    /// heat that glows in it as it fuses (dark until then).
    static func crackLayers(in bounds: CGRect, glow: CGFloat = 5, core: CGFloat = 1.1)
        -> (glow: CAShapeLayer, core: CAShapeLayer, heat: CAShapeLayer) {
        let halo = CAShapeLayer(), white = CAShapeLayer(), heat = CAShapeLayer()
        for (shape, width, colour) in [(halo, glow, sheen.withAlphaComponent(0.35)), (white, core, glint),
                                       (heat, core * 1.6, ember)] {
            shape.frame = bounds
            shape.fillColor = nil
            shape.strokeColor = colour.cgColor
            shape.lineWidth = width
            shape.lineJoin = .miter
            shape.miterLimit = 4
            shape.lineCap = .round
            shape.opacity = 0
        }
        white.shadowColor = glint.cgColor
        white.shadowRadius = 3
        white.shadowOpacity = 0.9
        white.shadowOffset = .zero
        heat.shadowColor = ember.cgColor
        heat.shadowRadius = 6
        heat.shadowOpacity = 1
        heat.shadowOffset = .zero
        return (halo, white, heat)
    }

    /// The point nearest the big corner of a panel `bounds` with `style`, and
    /// which way into the panel is from it.
    static func bigCorner(of bounds: CGRect, style: PanelStyle?) -> (point: CGPoint, inward: CGPoint) {
        let corner = style?.bigCut ?? .topLeading
        let leading = corner.contains(.topLeading) || corner.contains(.bottomLeading)
        let top = corner.contains(.topLeading) || corner.contains(.topTrailing)
        return (CGPoint(x: leading ? bounds.minX : bounds.maxX, y: top ? bounds.maxY : bounds.minY),
                CGPoint(x: leading ? 1 : -1, y: top ? -1 : 1))
    }

    /// Ripple rings sunk into the glass beside a knapped corner: quarter arcs
    /// round it, each further out.
    static func ripples(at corner: CGPoint, inward: CGPoint, size: CGFloat, count: Int = 3) -> CGPath {
        let path = CGMutablePath()
        let a0: CGFloat = inward.x > 0 ? 0 : .pi
        var a1: CGFloat = inward.y > 0 ? .pi / 2 : -.pi / 2
        if a1 - a0 > .pi { a1 -= 2 * .pi } else if a0 - a1 > .pi { a1 += 2 * .pi }
        for k in 0..<count {
            let r = size * (1.25 + 0.5 * CGFloat(k))
            // each ring a little shorter than the last, as a shell's are
            let trim = 0.1 + 0.07 * CGFloat(k)
            let points = (0...10).map { i -> CGPoint in
                let t = trim + (1 - 2 * trim) * CGFloat(i) / 10
                let a = a0 + (a1 - a0) * t
                return CGPoint(x: corner.x + r * cos(a), y: corner.y + r * sin(a))
            }
            path.addLines(between: points)
        }
        return path
    }
}

// MARK: - the glint

/// A glint sliding along an outline: a short bright stretch of the edge with
/// a star at its head, run on demand — nothing in between.
final class GlintRunner {
    let layer = CALayer()
    private let halo = CAShapeLayer()
    private let core = CAShapeLayer()
    private let star = CALayer()
    private(set) var points: [CGPoint] = []
    private var shaped: (CGRect, Int)?

    init(width: CGFloat = 1.3, star size: CGFloat = 26) {
        for (shape, lineWidth, colour) in [(halo, width * 4.5, Obsidian.sheen.withAlphaComponent(0.4)),
                                           (core, width, Obsidian.glint)] {
            shape.fillColor = nil
            shape.strokeColor = colour.cgColor
            shape.lineWidth = lineWidth
            shape.lineCap = .round
            shape.lineJoin = .round
            shape.strokeStart = 0
            shape.strokeEnd = 0
            layer.addSublayer(shape)
        }
        core.shadowColor = Obsidian.glint.cgColor
        core.shadowRadius = 4
        core.shadowOpacity = 1
        core.shadowOffset = .zero
        star.contents = Obsidian.star
        star.bounds = CGRect(x: 0, y: 0, width: size * 2, height: size * 2)
        star.compositingFilter = "screenBlendMode"
        star.opacity = 0
        layer.addSublayer(star)
        layer.opacity = 0
    }

    /// Follow `path` (its first subpath); recomputed only when it changed.
    func fit(path: CGPath, bounds: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer.frame = bounds
        halo.frame = layer.bounds
        core.frame = layer.bounds
        let outline = Tempest.outline(of: path, step: 4)
        let key = (path.boundingBox, outline.points.count)
        if let shaped, shaped.0 == key.0, shaped.1 == key.1 { return }
        shaped = key
        points = outline.points
        // stroked from the resampled points, so the star rides the line
        let line = CGMutablePath()
        if points.count > 1 { line.addLines(between: points) }
        halo.path = line
        core.path = line
    }

    /// How far round the outline the point nearest `p` is, 0…1.
    func fraction(nearest p: CGPoint) -> CGFloat {
        guard points.count > 1 else { return 0 }
        var best = 0
        var bestDistance = CGFloat.infinity
        for (i, q) in points.enumerated() {
            let d = hypot(q.x - p.x, q.y - p.y)
            if d < bestDistance { bestDistance = d; best = i }
        }
        return CGFloat(best) / CGFloat(points.count - 1)
    }

    /// Slide a glint `length` long (of the whole outline) from `from` over
    /// `span`, in `duration`. Running past the end wraps round.
    func run(from: CGFloat, span: CGFloat, length: CGFloat = 0.07, duration: CFTimeInterval, brightness: Float = 1) {
        guard points.count > 8, !Motion.reduced else { return }
        // keep within one lap: a run that would pass the end starts earlier
        let start = max(0, min(from, 1 - span))
        let lit = min(length, span * 0.5)
        let ease = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.25, 1)

        let head = CABasicAnimation(keyPath: "strokeEnd")
        head.fromValue = start + lit
        head.toValue = start + span
        let tail = CABasicAnimation(keyPath: "strokeStart")
        tail.fromValue = start
        tail.toValue = start + span - lit
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, brightness, brightness, 0]
        fade.keyTimes = [0, 0.12, 0.78, 1]
        let group = CAAnimationGroup()
        group.animations = [head, tail]
        group.duration = duration
        group.timingFunction = ease
        fade.duration = duration
        for shape in [halo, core] {
            shape.add(group, forKey: "glint")
        }

        let n = points.count - 1
        let first = Int((start + lit) * CGFloat(n)), last = Int((start + span) * CGFloat(n))
        let track = CAKeyframeAnimation(keyPath: "position")
        track.values = stride(from: first, through: max(first, last), by: 2).map { NSValue(point: points[min(n, $0)]) }
        track.duration = duration
        track.timingFunction = ease
        let twinkle = CAKeyframeAnimation(keyPath: "transform.scale")
        twinkle.values = [0.3, 1, 0.75, 1.1, 0.4]
        twinkle.keyTimes = [0, 0.15, 0.45, 0.75, 1]
        twinkle.duration = duration
        star.add(track, forKey: "track")
        star.add(fade, forKey: "fade")
        star.add(twinkle, forKey: "twinkle")
        layer.opacity = 1
        layer.add(fade, forKey: "fade")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = 0
        CATransaction.commit()
    }

    func stop() {
        for shape in [halo, core] { shape.removeAllAnimations() }
        star.removeAllAnimations()
        layer.removeAllAnimations()
    }
}

// MARK: - menus

/// Over an Obsidian menu: a hairline round the knapped outline, bright where
/// light from above catches it and dimming down the sides; ripple rings sunk
/// into the glass beside the big corner, with a coal of heat at its heart; a
/// faint band of sheen across the polished face; and a glint that runs the
/// whole edge as the panel opens, then slides along a stretch of it every
/// few seconds while it is up. Closing, chips fly off the big corner.
final class ObsidianChromeView: NSView, ThemeChrome {
    private let depth = CAShapeLayer()
    private let depthMask = CAShapeLayer()
    private let polish = CAGradientLayer()
    private let sweep = CAGradientLayer()
    private let faceMask = CAShapeLayer()
    private let rim = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    private let ripples = CAShapeLayer()
    private let coal = CALayer()
    private let glint = GlintRunner(width: 1.3, star: 24)
    private let chips = CAEmitterLayer()
    private var corner: (point: CGPoint, inward: CGPoint) = (.zero, CGPoint(x: 1, y: -1))
    private var generation = 0
    private var lastSize: CGSize = .zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false

        // depth: the sheen sunk just inside the edge, baked
        depth.fillColor = nil
        depth.strokeColor = Obsidian.deep.withAlphaComponent(0.5).cgColor
        depth.lineWidth = 26
        depth.mask = depthMask
        layer?.addSublayer(depth)

        // the polished face: one faint diagonal band of sheen
        let face = CALayer()
        face.mask = faceMask
        polish.colors = [NSColor.clear.cgColor, Obsidian.sheen.withAlphaComponent(0.07).cgColor,
                         Obsidian.glint.withAlphaComponent(0.05).cgColor, Obsidian.sheen.withAlphaComponent(0.07).cgColor,
                         NSColor.clear.cgColor]
        polish.locations = [0.28, 0.38, 0.42, 0.47, 0.6]
        polish.startPoint = CGPoint(x: 0, y: 1)
        polish.endPoint = CGPoint(x: 1, y: 0)
        face.addSublayer(polish)
        // and a brighter band, swept across as it opens
        sweep.colors = [NSColor.clear.cgColor, Obsidian.glint.withAlphaComponent(0.13).cgColor, NSColor.clear.cgColor]
        sweep.locations = [-0.3, -0.2, -0.1]
        sweep.startPoint = CGPoint(x: 0, y: 1)
        sweep.endPoint = CGPoint(x: 1, y: 0)
        face.addSublayer(sweep)
        layer?.addSublayer(face)
        self.face = face

        ripples.fillColor = nil
        ripples.strokeColor = Obsidian.glint.withAlphaComponent(0.11).cgColor
        ripples.lineWidth = 0.7
        layer?.addSublayer(ripples)

        // the rim: cold white along the top, sheen down the sides
        rim.colors = [Obsidian.glint.withAlphaComponent(0.8).cgColor, Obsidian.sheen.withAlphaComponent(0.45).cgColor,
                      Obsidian.sheen.withAlphaComponent(0.16).cgColor]
        rim.locations = [0, 0.35, 1]
        rim.startPoint = CGPoint(x: 0.5, y: 1)
        rim.endPoint = CGPoint(x: 0.5, y: 0)
        rimMask.fillColor = nil
        rimMask.strokeColor = NSColor.black.cgColor
        rimMask.lineWidth = 1.1
        rim.mask = rimMask
        layer?.addSublayer(rim)

        coal.contents = Arcane.mote
        coal.backgroundColor = nil
        coal.bounds = CGRect(x: 0, y: 0, width: 12, height: 12)
        coal.compositingFilter = "screenBlendMode"
        coal.opacity = 0
        layer?.addSublayer(coal)
        coalTint.frame = coal.bounds
        coalTint.backgroundColor = Obsidian.ember.cgColor
        coalTint.compositingFilter = "multiplyBlendMode"
        coal.addSublayer(coalTint)

        layer?.addSublayer(glint.layer)

        chips.emitterShape = .point
        chips.renderMode = .unordered
        chips.birthRate = 0
        chips.emitterCells = Obsidian.chips(rate: 120, velocity: 120, lifetime: 0.7, scale: 0.42)
        layer?.addSublayer(chips)
    }

    private var face = CALayer()
    private let coalTint = CALayer()

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func fit(size: NSSize, style: PanelStyle?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let bounds = CGRect(origin: .zero, size: size)
        let edge = style.map { PanelGeometry.path(in: bounds.insetBy(dx: 0.6, dy: 0.6), style: $0) }
            ?? CGPath(roundedRect: bounds.insetBy(dx: 0.6, dy: 0.6), cornerWidth: 6, cornerHeight: 6, transform: nil)
        for shape in [depth, depthMask, rimMask, faceMask, ripples] { shape.frame = bounds }
        face.frame = bounds
        polish.frame = bounds
        sweep.frame = bounds
        rim.frame = bounds
        chips.frame = bounds
        glint.fit(path: edge, bounds: bounds)
        guard size != lastSize else { return }
        lastSize = size
        depth.path = edge
        depthMask.path = edge
        depth.shouldRasterize = true
        depth.rasterizationScale = NSScreen.main?.backingScaleFactor ?? 2
        rimMask.path = edge
        faceMask.path = edge
        corner = Obsidian.bigCorner(of: bounds, style: style)
        let knap = (style?.fracture ?? Obsidian.panelFracture) * 1.35
        ripples.path = Obsidian.ripples(at: corner.point, inward: corner.inward, size: knap)
        // the coal sits where the scoop is deepest
        coal.position = CGPoint(x: corner.point.x + corner.inward.x * knap * 0.62,
                                y: corner.point.y + corner.inward.y * knap * 0.62)
        chips.emitterPosition = coal.position
    }

    func powerOn() {
        generation += 1
        let gen = generation
        coal.opacity = 0.75
        if !Motion.reduced {
            coal.add(breathing(from: 0.35, period: 2.6), forKey: "breathe")
        }
        guard !Motion.reduced else { return }
        // light catches the face as it fuses, then the whole edge
        let pass = CABasicAnimation(keyPath: "locations")
        pass.fromValue = [-0.3, -0.2, -0.1]
        pass.toValue = [1.1, 1.2, 1.3]
        pass.duration = 0.9
        pass.beginTime = CACurrentMediaTime() + 0.18
        pass.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        sweep.add(pass, forKey: "pass")
        let from = glint.fraction(nearest: corner.point)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.generation == gen else { return }
            self.glint.run(from: from, span: min(0.5, 1 - from), length: 0.06, duration: 1.0)
        }
        glints(gen, after: 3.2 + Double.random(in: 0...1.5))
    }

    func powerOff() {
        generation += 1
        glint.stop()
        coal.removeAllAnimations()
        coal.opacity = 0
        if !Motion.reduced { Arcane.burst(chips, strength: 1, for: 0.06) }
    }

    /// A glint along a stretch of the edge, now and then, while open.
    private func glints(_ gen: Int, after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.generation == gen, self.window != nil else { return }
            let span = CGFloat.random(in: 0.18...0.32)
            self.glint.run(from: .random(in: 0...(1 - span)), span: span, duration: Double(span) * 4.2,
                           brightness: .random(in: 0.65...1))
            self.glints(gen, after: Double.random(in: 4.5...8))
        }
    }
}

// MARK: - the frame

/// Over the frame, per display: a hairline of black glass round the opening,
/// faintly lit. When the light comes round, a glint slides along a long
/// stretch of it, a star at its head; every third time, a crack runs in from
/// the rim, glows with heat, fuses and is gone, and a few embers lift behind
/// the windows. Then it rests.
final class ObsidianFramePanel: FrameOverlayPanel {
    private var recurring: [Recurring] = []
    private var passes = 0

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
        edge.strokeColor = Obsidian.sheen.withAlphaComponent(0.34).cgColor
        edge.lineWidth = 1
        edge.shadowColor = Obsidian.sheen.cgColor
        edge.shadowRadius = 9
        edge.shadowOpacity = 0.5
        edge.shadowOffset = .zero
        edge.bakeGlow(shape: path, width: 1)
        root.layer?.addSublayer(edge)

        let glint = GlintRunner(width: 1.5, star: 30)
        glint.fit(path: path, bounds: bounds)
        root.layer?.addSublayer(glint.layer)

        let crack = Obsidian.crackLayers(in: bounds, glow: 5, core: 1.1)
        for shape in [crack.glow, crack.core, crack.heat] { root.layer?.addSublayer(shape) }
        let chips = CAEmitterLayer()
        chips.frame = bounds
        chips.emitterShape = .point
        chips.renderMode = .unordered
        chips.birthRate = 0
        chips.emitterCells = Obsidian.chips(rate: 90, velocity: 90, lifetime: 0.8, scale: 0.4)
        root.layer?.addSublayer(chips)

        // embers behind the windows, at the foot of each side
        let embers = CAEmitterLayer()
        embers.frame = bounds
        embers.emitterShape = .line
        embers.emitterPosition = CGPoint(x: bounds.midX, y: opening.minY + 4)
        embers.emitterSize = CGSize(width: opening.width, height: 1)
        embers.renderMode = .additive
        embers.birthRate = 0
        embers.emitterCells = Obsidian.embers(rate: 7, velocity: 26, lifetime: 4.5, scale: 0.22)
        backdrop.root.layer?.addSublayer(embers)

        let period = Obsidian.glintPeriod
        recurring.append(Recurring(every: period, after: Recurring.untilNext(period) + 0.4) { [weak self] in
            guard let self, !Motion.reduced else { return }
            self.passes += 1
            var dice = Tempest.Dice(self.passes * 31 + Int(bounds.width))
            let span = 0.22 + 0.14 * dice.next()
            glint.run(from: dice.next() * (1 - span), span: span, length: 0.035, duration: 2.2)

            guard self.passes % 3 == 0, glint.points.count > 8 else { return }
            // a crack runs in from the rim, glows, and fuses
            let at = glint.points[Int(dice.next() * CGFloat(glint.points.count - 1))]
            let toward = CGPoint(x: opening.midX - at.x, y: opening.midY - at.y)
            let angle = atan2(toward.y, toward.x) + (dice.next() - 0.5) * 0.6
            var crackDice = Tempest.Dice(self.passes)
            let run = Obsidian.crack(from: at, angle: angle, length: 70 + 90 * dice.next(), dice: &crackDice, step: 22)
            let shape = CGMutablePath()
            shape.addLines(between: run)
            if run.count > 2 {
                let from = run[run.count / 2]
                shape.addLines(between: Obsidian.crack(from: from, angle: angle + 0.7, length: 30, dice: &crackDice, step: 12))
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for layer in [crack.glow, crack.core, crack.heat] { layer.path = shape }
            chips.emitterPosition = at
            CATransaction.commit()
            ObsidianFuse.fuse(crack, over: 2.4, after: 1.0)
            Arcane.burst(chips, strength: 0.6, for: 0.05)
            embers.gust(for: 3)
        })
    }
}

// MARK: - the bar

/// Black glass along the bar's foot: a hairline brightest in the middle.
/// When the light comes round, a glint streaks from end to end along it, a
/// star at its head — a beat after the frame's.
struct ObsidianBarTrim: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ObsidianBarTrimView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class ObsidianBarTrimView: NSView {
    private let base = CAGradientLayer()
    private let streak = CAGradientLayer()
    private let star = CALayer()
    private var recurring: [Recurring] = []
    private var passes = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        base.colors = [Obsidian.sheen.withAlphaComponent(0).cgColor, Obsidian.sheen.withAlphaComponent(0.4).cgColor,
                       Obsidian.glint.withAlphaComponent(0.55).cgColor, Obsidian.sheen.withAlphaComponent(0.4).cgColor,
                       Obsidian.sheen.withAlphaComponent(0).cgColor]
        base.locations = [0, 0.22, 0.5, 0.78, 1]
        base.startPoint = CGPoint(x: 0, y: 0.5)
        base.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(base)

        streak.colors = [Obsidian.glint.withAlphaComponent(0).cgColor, Obsidian.glint.cgColor,
                         Obsidian.glint.withAlphaComponent(0).cgColor]
        streak.locations = [0, 0.85, 1]
        streak.startPoint = CGPoint(x: 0, y: 0.5)
        streak.endPoint = CGPoint(x: 1, y: 0.5)
        streak.shadowColor = Obsidian.glint.cgColor
        streak.shadowRadius = 4
        streak.shadowOpacity = 0.9
        streak.shadowOffset = .zero
        streak.opacity = 0
        layer?.addSublayer(streak)

        star.contents = Obsidian.star
        star.bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
        star.compositingFilter = "screenBlendMode"
        star.opacity = 0
        layer?.addSublayer(star)

        let period = Obsidian.glintPeriod
        recurring = [Recurring(every: period, after: Recurring.untilNext(period) + 1.1) { [weak self] in self?.pass() }]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1)
        streak.bounds = CGRect(x: 0, y: 0, width: min(220, bounds.width * 0.18), height: 1.4)
        streak.shadowPath = CGPath(rect: streak.bounds, transform: nil)
        CATransaction.commit()
    }

    private func pass() {
        guard !Motion.reduced, bounds.width > 40 else { return }
        passes += 1
        let rightward = passes % 2 == 1
        let length = streak.bounds.width
        let y: CGFloat = 0.7
        let from = CGPoint(x: rightward ? -length : bounds.width + length, y: y)
        let to = CGPoint(x: rightward ? bounds.width + length : -length, y: y)
        let ease = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.25, 1)
        let duration = 1.8
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // the streak's bright end leads
        streak.transform = CATransform3DMakeScale(rightward ? 1 : -1, 1, 1)
        streak.position = to
        star.position = to
        CATransaction.commit()
        for (layer, lead) in [(streak as CALayer, CGFloat(0)), (star, length / 2 * (rightward ? 1 : -1))] {
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = NSValue(point: CGPoint(x: from.x + lead, y: y))
            move.toValue = NSValue(point: CGPoint(x: to.x + lead, y: y))
            move.duration = duration
            move.timingFunction = ease
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 1, 0]
            fade.keyTimes = [0, 0.12, 0.85, 1]
            fade.duration = duration
            layer.add(move, forKey: "move")
            layer.add(fade, forKey: "fade")
        }
    }
}

// MARK: - switching in

/// Switching to Obsidian: the light drops and the screen is struck like a
/// pane of glass — a star of light at the impact, cracks racing out from it
/// to the edges and rings of them joining the spokes, chips flying. Then the
/// cracks fill with heat, glow ember and fuse; the heat cools; and a band of
/// light sweeps across the whole screen, polishing it back into smooth glass.
enum ObsidianFuse {
    private static var panels: [NSPanel] = []

    /// Fuse a crack (`Obsidian.crackLayers`): white at once, then the heat
    /// comes into it while the white goes, then the heat cools.
    static func fuse(_ crack: (glow: CAShapeLayer, core: CAShapeLayer, heat: CAShapeLayer),
                     over duration: CFTimeInterval, after hold: CFTimeInterval, draw: CFTimeInterval = 0.35) {
        let now = CACurrentMediaTime()
        func animate(_ layer: CALayer, _ key: String, _ values: [Any], _ times: [NSNumber], _ length: CFTimeInterval,
                     begin: CFTimeInterval = 0) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values
            a.keyTimes = times
            a.duration = length
            a.beginTime = now + begin
            a.fillMode = .both
            a.isRemovedOnCompletion = true
            layer.add(a, forKey: key)
        }
        let total = hold + duration
        let whiteOut = NSNumber(value: (hold + duration * 0.25) / total)
        let heatIn = NSNumber(value: hold / total)
        let heatPeak = NSNumber(value: (hold + duration * 0.2) / total)
        for layer in [crack.glow, crack.core] {
            animate(layer, "opacity", [0, 1, 1, 0], [0, 0.02, heatIn, whiteOut], total)
            animate(layer, "strokeEnd", [0, 1], [0, 1], draw)
        }
        animate(crack.heat, "opacity", [0, 0, 1, 0.7, 0], [0, heatIn, heatPeak, NSNumber(value: (hold + duration * 0.5) / total), 1],
                total)
        animate(crack.heat, "strokeEnd", [0, 1], [0, 1], draw)
    }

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
            let now = CACurrentMediaTime()

            func animate(_ layer: CALayer, _ key: String, values: [Any], times: [NSNumber], duration: Double,
                         begin: Double = 0, ease: CAMediaTimingFunction? = nil) {
                let a = CAKeyframeAnimation(keyPath: key)
                a.values = values
                a.keyTimes = times
                a.duration = duration
                a.beginTime = now + begin
                a.fillMode = .both
                a.isRemovedOnCompletion = false
                if let ease { a.timingFunction = ease }
                layer.add(a, forKey: key)
            }

            let dark = CAGradientLayer()
            dark.frame = bounds
            dark.type = .radial
            dark.colors = [Obsidian.glass.withAlphaComponent(0.62).cgColor, Obsidian.glass.withAlphaComponent(0.86).cgColor]
            dark.startPoint = CGPoint(x: 0.5, y: 0.5)
            dark.endPoint = CGPoint(x: 1.1, y: 1.1)
            dark.opacity = 0
            root.layer?.addSublayer(dark)

            // struck a little off centre, each display somewhere of its own
            var dice = Tempest.Dice(41 + index * 9)
            let impact = CGPoint(x: bounds.width * (0.4 + 0.2 * dice.next()), y: bounds.height * (0.42 + 0.18 * dice.next()))
            let reach = hypot(bounds.width, bounds.height) * 0.62
            let web = Obsidian.web(at: impact, reach: reach, seed: 7 + index * 13, spokes: 13, rings: 4)

            let spokes = Obsidian.crackLayers(in: bounds, glow: 7, core: 1.4)
            let rings = Obsidian.crackLayers(in: bounds, glow: 6, core: 1.1)
            for (layers, path) in [(spokes, web.spokes), (rings, web.rings)] {
                for shape in [layers.glow, layers.core, layers.heat] {
                    shape.path = path
                    root.layer?.addSublayer(shape)
                }
            }

            let star = CALayer()
            star.contents = Obsidian.star
            star.bounds = CGRect(x: 0, y: 0, width: 320, height: 320)
            star.position = impact
            star.compositingFilter = "screenBlendMode"
            star.opacity = 0
            root.layer?.addSublayer(star)

            let chips = CAEmitterLayer()
            chips.frame = bounds
            chips.emitterShape = .point
            chips.emitterPosition = impact
            chips.renderMode = .unordered
            chips.birthRate = 0
            chips.emitterCells = Obsidian.chips(rate: 420, velocity: 420, lifetime: 1.4, scale: 0.8)
            root.layer?.addSublayer(chips)

            let embers = CAEmitterLayer()
            embers.frame = bounds
            embers.emitterShape = .point
            embers.emitterPosition = impact
            embers.renderMode = .additive
            embers.birthRate = 0
            embers.emitterCells = Obsidian.embers(rate: 90, velocity: 60, lifetime: 2.2, scale: 0.4)
            root.layer?.addSublayer(embers)

            // the polish: a band of light swept corner to corner
            let polish = CAGradientLayer()
            polish.frame = bounds
            polish.colors = [NSColor.clear.cgColor, Obsidian.sheen.withAlphaComponent(0.14).cgColor,
                             Obsidian.glint.withAlphaComponent(0.3).cgColor, Obsidian.sheen.withAlphaComponent(0.14).cgColor,
                             NSColor.clear.cgColor]
            polish.locations = [-0.4, -0.3, -0.25, -0.2, -0.1]
            polish.startPoint = CGPoint(x: 0, y: 1)
            polish.endPoint = CGPoint(x: 1, y: 0)
            root.layer?.addSublayer(polish)

            panel.contentView = root
            panel.orderFrontRegardless()

            let strike = 0.3
            animate(dark, "opacity", values: [0, 1, 1, 0], times: [0, 0.08, 0.6, 1], duration: 3.6)
            animate(star, "opacity", values: [0, 1, 0.5, 0], times: [0, 0.06, 0.3, 1], duration: 0.9, begin: strike)
            animate(star, "transform.scale", values: [0.2, 1.2, 0.8], times: [0, 0.1, 1], duration: 0.9, begin: strike)
            let racing = CAMediaTimingFunction(controlPoints: 0.15, 0.7, 0.3, 1)
            for (layers, begin, draw) in [(spokes, strike, 0.5), (rings, strike + 0.28, 0.45)] {
                let hold = 1.0 - (begin - strike)
                for shape in [layers.glow, layers.core] {
                    animate(shape, "strokeEnd", values: [0, 1], times: [0, 1], duration: draw, begin: begin, ease: racing)
                    animate(shape, "opacity", values: [0, 1, 1, 0], times: [0, 0.02, NSNumber(value: hold / 2.4),
                                                                              NSNumber(value: (hold + 0.5) / 2.4)],
                            duration: 2.4, begin: begin)
                }
                animate(layers.heat, "strokeEnd", values: [0, 1], times: [0, 1], duration: draw, begin: begin, ease: racing)
                animate(layers.heat, "opacity", values: [0, 0, 1, 0.65, 0],
                        times: [0, NSNumber(value: hold / 2.4), NSNumber(value: (hold + 0.35) / 2.4),
                                NSNumber(value: (hold + 0.75) / 2.4), 1],
                        duration: 2.4, begin: begin)
            }
            animate(polish, "locations", values: [[-0.4, -0.3, -0.25, -0.2, -0.1], [1.1, 1.2, 1.25, 1.3, 1.4]],
                    times: [0, 1], duration: 1.1, begin: 2.2, ease: CAMediaTimingFunction(controlPoints: 0.45, 0, 0.3, 1))
            DispatchQueue.main.asyncAfter(deadline: .now() + strike) {
                Arcane.burst(chips, strength: 1, for: 0.08)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + strike + 1.1) {
                Arcane.burst(embers, strength: 1, for: 0.25)
            }
            return panel
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.8) {
            for panel in panels { panel.orderOut(nil) }
            panels.removeAll()
        }
    }
}

// MARK: - SwiftUI pieces

/// A knapped shard of glass: an uneven five-sided point, its edges bowed by
/// the curved breaks that made it.
struct ShardShape: Shape {
    func path(in rect: CGRect) -> Path {
        let corners: [(CGFloat, CGFloat)] = [(0.52, 0), (0.94, 0.3), (0.8, 0.88), (0.36, 1), (0.05, 0.44)]
        func p(_ c: (CGFloat, CGFloat)) -> CGPoint { CGPoint(x: rect.minX + c.0 * rect.width, y: rect.minY + c.1 * rect.height) }
        var path = Path()
        path.move(to: p(corners[0]))
        for i in 1...corners.count {
            let a = p(corners[i - 1]), b = p(corners[i % corners.count])
            // each edge bows out a little, the way a conchoidal break does
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let centre = CGPoint(x: rect.midX, y: rect.midY)
            let out = CGPoint(x: (mid.x - centre.x) * 0.08, y: (mid.y - centre.y) * 0.08)
            path.addQuadCurve(to: b, control: CGPoint(x: mid.x + out.x, y: mid.y + out.y))
        }
        path.closeSubpath()
        return path
    }
}

/// The ridges between a shard's facets.
struct ShardFacets: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height) }
        var path = Path()
        path.move(to: p(0.52, 0)); path.addLine(to: p(0.48, 0.52)); path.addLine(to: p(0.36, 1))
        path.move(to: p(0.48, 0.52)); path.addLine(to: p(0.94, 0.3))
        path.move(to: p(0.48, 0.52)); path.addLine(to: p(0.8, 0.88))
        path.move(to: p(0.05, 0.44)); path.addLine(to: p(0.3, 0.46))
        return path
    }
}

/// A rectangle with its top leading corner knapped away in a curved scoop,
/// the others just eased.
struct ChippedRect: Shape {
    var chip: CGFloat = 8
    var radius: CGFloat = 3

    func path(in rect: CGRect) -> Path {
        let c = min(chip, min(rect.width, rect.height) / 2)
        let r = min(radius, min(rect.width, rect.height) / 4)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + c))
        // the scoop, sunk into the corner
        path.addQuadCurve(to: CGPoint(x: rect.minX + c, y: rect.minY),
                          control: CGPoint(x: rect.minX + c * 0.62, y: rect.minY + c * 0.62))
        path.closeSubpath()
        return path
    }
}

/// Slides a band along `x` by `phase`: 0 before its parent, 1 past it.
private struct Sliding: ViewModifier, Animatable {
    var phase: CGFloat
    let travel: CGFloat

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func body(content: Content) -> some View {
        content.offset(x: -travel / 2 + phase * travel)
    }
}

/// A band of light sliding across its parent, the way a glint crosses
/// polished glass: once as it appears, then every `period` seconds (never
/// again, if nil). Nothing moves in between.
struct GlintSweep: View {
    var colour: Color = .white
    var strength: Double = 0.45
    var period: Double? = 6
    var duration: Double = 0.9
    var delay: Double = 0.15
    var live = true

    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let band = max(18, min(90, geo.size.width * 0.3))
            LinearGradient(colors: [colour.opacity(0), colour.opacity(strength), colour.opacity(0)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: band, height: geo.size.height * 2.4)
                .rotationEffect(.degrees(20))
                .frame(width: geo.size.width, height: geo.size.height)
                .modifier(Sliding(phase: phase, travel: geo.size.width + band * 2))
        }
        .clipped()
        .allowsHitTesting(false)
        .task(id: live) {
            guard live, !Motion.reduced else { return }
            try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
            while !Task.isCancelled {
                var reset = Transaction()
                reset.disablesAnimations = true
                withTransaction(reset) { phase = 0 }
                try? await Task.sleep(nanoseconds: 30_000_000)
                withAnimation(.timingCurve(0.45, 0, 0.25, 1, duration: duration)) { phase = 1 }
                guard let period else { return }
                try? await Task.sleep(nanoseconds: UInt64(period * 1e9))
            }
        }
    }
}

/// Lettering cut from black glass: cold white falling to the sheen, a glint
/// crossing the letters now and then.
struct GlassText: View {
    let text: String
    let font: Font
    let sheen: Color
    var glint: Color = .white
    var period: Double? = 7
    var live = true

    var body: some View {
        let letters = Text(text).font(font)
        letters
            .foregroundStyle(LinearGradient(colors: [glint, glint.opacity(0.92), sheen], startPoint: .top, endPoint: .bottom))
            .overlay {
                GlintSweep(colour: .white, strength: 0.95, period: period, duration: 1.1, delay: 0.35, live: live)
                    .mask(letters)
            }
            .shadow(color: sheen.opacity(0.35), radius: 6)
    }
}

/// A hairline of glass: brightest in the middle, gone at the ends.
struct GlassLine: View {
    let sheen: Color
    var glint: Color = .white

    var body: some View {
        LinearGradient(colors: [sheen.opacity(0), sheen.opacity(0.5), glint.opacity(0.8), sheen.opacity(0.5), sheen.opacity(0)],
                       startPoint: .leading, endPoint: .trailing)
            .frame(height: 1)
    }
}

/// Glowing coal: a speck of ember heat, breathing.
struct EmberCoal: View {
    var size: CGFloat = 5
    var lit = true

    @State private var breathe = false

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Color(nsColor: Obsidian.ember).opacity(0.95), Color(nsColor: Obsidian.ember).opacity(0)],
                                 center: .center, startRadius: 0, endRadius: size))
            .overlay(Circle().fill(Color(nsColor: Obsidian.ember)).frame(width: size * 0.55, height: size * 0.55))
            .frame(width: size * 2, height: size * 2)
            .shadow(color: Color(nsColor: Obsidian.ember).opacity(lit ? 0.9 : 0), radius: 4)
            .opacity(lit ? (breathe ? 1 : 0.6) : 0.25)
            .onAppear {
                guard !Motion.reduced else { return }
                withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { breathe = true }
            }
            .allowsHitTesting(false)
    }
}

/// A shard of obsidian: black glass with its facets lit along the ridges, a
/// glint crossing it now and then, heat in it if `hot`.
struct ObsidianShard: View {
    let sheen: Color
    var lit = false
    var hot = false
    var period: Double? = 5

    var body: some View {
        ZStack {
            if hot {
                Circle()
                    .fill(RadialGradient(colors: [Color(nsColor: Obsidian.ember).opacity(0.55), .clear],
                                         center: .center, startRadius: 0, endRadius: 40))
                    .scaleEffect(1.3)
            }
            ShardShape()
                .fill(lit
                      ? AnyShapeStyle(LinearGradient(colors: [.white, sheen, sheen.opacity(0.55)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                      : AnyShapeStyle(LinearGradient(colors: [sheen.opacity(0.32), Color(nsColor: Obsidian.glass),
                                                              sheen.opacity(0.14)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing)))
            ShardFacets()
                .stroke(lit ? Color.white.opacity(0.6) : sheen.opacity(0.35), lineWidth: 0.7)
                .clipShape(ShardShape())
            ShardShape()
                .stroke(LinearGradient(colors: [.white.opacity(0.95), sheen.opacity(0.5)], startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.9)
            GlintSweep(colour: .white, strength: lit ? 0.7 : 0.5, period: period, duration: 0.8)
                .mask(ShardShape())
        }
        .shadow(color: (lit ? sheen : Color.black).opacity(lit ? 0.7 : 0.5), radius: lit ? 8 : 4)
    }
}

// MARK: - the kit

/// The header: the icon on a shard of black glass, its facets lit; the title
/// cut in glass in wide capitals, a glint crossing it; a hairline of glass
/// under it with the light sliding along it; a coal of heat by the subtitle.
struct ObsidianHeader<Trailing: View>: View {
    let icon: String
    let title: String
    var subtitle: String?
    let palette: KitPalette
    let trailing: Trailing

    @State private var arrived = false

    var body: some View {
        HStack(spacing: 13) {
            ZStack {
                ObsidianShard(sheen: palette.accent, period: 9)
                    .frame(width: 38, height: 40)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(LinearGradient(colors: [.white, palette.highlight], startPoint: .top, endPoint: .bottom))
                    .shadow(color: palette.accent, radius: 4)
                    .symbolEffect(.bounce, value: arrived)
            }
            .frame(width: 44, height: 44)
            .scaleEffect(arrived ? 1 : 0.92)
            .opacity(arrived ? 1 : 0)

            VStack(alignment: .leading, spacing: 3) {
                GlassText(text: title.uppercased(), font: .system(size: 16, weight: .light).width(.expanded),
                          sheen: palette.accent, glint: palette.highlight, period: 9, live: arrived)
                    .tracking(2.6)
                if let subtitle {
                    HStack(spacing: 6) {
                        EmberCoal(size: 3)
                        Text(subtitle)
                            .font(.system(size: 10.5, weight: .regular).width(.expanded))
                            .tracking(0.6)
                            .foregroundColor(palette.foreground.opacity(0.62))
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
        .overlay(alignment: .bottom) {
            GlassLine(sheen: palette.accent, glint: palette.highlight)
                .overlay { GlintSweep(colour: .white, strength: 1, period: 9, duration: 1.3, delay: 0.5, live: arrived) }
                .padding(.horizontal, 18)
                .opacity(arrived ? 1 : 0)
        }
        .onAppear {
            // glass is set, not thrown: in firmly, no bounce
            withAnimation(.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.45).delay(0.05)) { arrived = true }
        }
    }
}

/// The armed row: a slab of polished black glass, its top edge catching the
/// light, a glint crossing it as it's armed, and a sliver of ember heat at
/// its leading edge — the one warm thing on the panel.
struct ObsidianCard: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let palette: KitPalette
    let highlight: Namespace.ID

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    ChippedRect(chip: 7)
                        .fill(palette.accent.opacity(hovered ? 0.08 : 0.025))
                        .overlay(ChippedRect(chip: 7).stroke(palette.accent.opacity(hovered ? 0.28 : 0), lineWidth: 0.7))
                    if selected {
                        ZStack {
                            ChippedRect(chip: 9)
                                .fill(LinearGradient(colors: [palette.accent.opacity(0.24), palette.accent.opacity(0.08),
                                                              Color(nsColor: Obsidian.glass).opacity(0.3)],
                                                     startPoint: .top, endPoint: .bottom))
                            ChippedRect(chip: 9)
                                .stroke(LinearGradient(colors: [palette.highlight.opacity(0.85), palette.accent.opacity(0.3),
                                                                palette.accent.opacity(0.12)],
                                                       startPoint: .top, endPoint: .bottom),
                                        lineWidth: 0.9)
                            GlintSweep(colour: .white, strength: 0.22, period: nil, duration: 0.7, delay: 0.05)
                                .clipShape(ChippedRect(chip: 9))
                            HStack {
                                Capsule()
                                    .fill(LinearGradient(colors: [Color(nsColor: Obsidian.ember).opacity(0.5),
                                                                  Color(nsColor: Obsidian.ember),
                                                                  Color(nsColor: Obsidian.ember).opacity(0.5)],
                                                         startPoint: .top, endPoint: .bottom))
                                    .frame(width: 2, height: 16)
                                    .shadow(color: Color(nsColor: Obsidian.ember), radius: 4)
                                    .offset(x: -1)
                                Spacer()
                            }
                        }
                        .shadow(color: palette.accent.opacity(0.25), radius: 10)
                        .matchedGeometryEffect(id: "kit-armed", in: highlight)
                    }
                }
            }
            .animation(.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.28), value: selected)
            .animation(.kHover, value: hovered)
    }
}

/// The icon on a shard: dark glass at rest; live, lit cold white along its
/// facets, with heat glowing beneath it.
struct ObsidianIconBubble: View {
    let symbol: String
    let active: Bool
    let palette: KitPalette
    let size: CGFloat

    var body: some View {
        ZStack {
            ObsidianShard(sheen: palette.accent, lit: active, hot: active, period: active ? 4.5 : nil)
                .frame(width: size, height: size * 1.04)
            Image(systemName: symbol)
                .font(.system(size: size * 0.32, weight: .medium))
                .foregroundColor(active ? Color(nsColor: Obsidian.glass) : palette.foreground.opacity(0.82))
                .symbolEffect(.bounce, value: active)
        }
        .frame(width: size + 10, height: size + 10)
        .animation(.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.3), value: active)
    }
}

/// The toggle: a slot cut in black glass and a shard riding it; on, the shard
/// is lit cold white and heat glows along the slot's floor.
struct ObsidianToggle: View {
    let isOn: Bool
    let travelling: Bool
    let palette: KitPalette

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            ChippedRect(chip: 6, radius: 4)
                .fill(isOn
                      ? AnyShapeStyle(LinearGradient(colors: [palette.accent.opacity(0.2), palette.accent.opacity(0.36)],
                                                     startPoint: .leading, endPoint: .trailing))
                      : AnyShapeStyle(Color.white.opacity(0.04)))
                .overlay(ChippedRect(chip: 6, radius: 4)
                    .stroke(LinearGradient(colors: [palette.highlight.opacity(isOn ? 0.75 : 0.3), palette.accent.opacity(0.15)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.9))
                .overlay(alignment: .bottom) {
                    if isOn {
                        Capsule()
                            .fill(Color(nsColor: Obsidian.ember))
                            .frame(height: 1.2)
                            .padding(.horizontal, 7)
                            .padding(.bottom, 2)
                            .shadow(color: Color(nsColor: Obsidian.ember), radius: 3)
                            .transition(.opacity)
                    }
                }
            ObsidianShard(sheen: palette.accent, lit: isOn, period: nil)
                .frame(width: travelling ? 20 : 15, height: 16)
                .padding(.horizontal, 4)
        }
        .frame(width: 44, height: 22)
        .contentShape(Rectangle())
    }
}

/// A status word in glass, a coal of heat beside it while it's lit.
struct ObsidianPill: View {
    let text: String
    let lit: Bool
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 5) {
            if lit {
                EmberCoal(size: 2.6)
            } else {
                Circle().stroke(palette.dim.opacity(0.7), lineWidth: 0.8).frame(width: 5, height: 5)
            }
            Text(text.uppercased())
                .font(.system(size: 9, weight: .regular).width(.expanded))
                .tracking(1.1)
        }
        .foregroundColor(lit ? palette.highlight : palette.dim)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(
            ChippedRect(chip: 5, radius: 2.5)
                .fill(lit ? palette.accent.opacity(0.16) : Color.white.opacity(0.03))
                .overlay(ChippedRect(chip: 5, radius: 2.5).stroke(palette.accent.opacity(lit ? 0.55 : 0.18), lineWidth: 0.7))
        )
        .animation(.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.3), value: lit)
    }
}

/// Keys on chips of black glass, their top edges catching the light; labels
/// in wide, quiet capitals.
struct ObsidianHints: View {
    let hints: [(key: String, label: String)]
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                HStack(spacing: 5) {
                    Text(hint.key.uppercased())
                        .font(.system(size: 9.5, weight: .medium).width(.expanded))
                        .foregroundColor(palette.highlight)
                        .padding(.horizontal, 7)
                        .frame(minHeight: 18)
                        .background(
                            ChippedRect(chip: 5, radius: 3)
                                .fill(LinearGradient(colors: [palette.accent.opacity(0.2), Color(nsColor: Obsidian.glass).opacity(0.6)],
                                                     startPoint: .top, endPoint: .bottom))
                                .overlay(ChippedRect(chip: 5, radius: 3)
                                    .stroke(LinearGradient(colors: [palette.highlight.opacity(0.7), palette.accent.opacity(0.15)],
                                                           startPoint: .top, endPoint: .bottom),
                                            lineWidth: 0.8))
                        )
                    Text(hint.label.uppercased())
                        .font(.system(size: 9, weight: .regular).width(.expanded))
                        .tracking(0.9)
                        .foregroundColor(palette.foreground.opacity(0.6))
                }
            }
        }
        .lineLimit(1)
    }
}

/// The empty state: a great shard of obsidian turning slowly in the dark,
/// light sliding over its facets, heat glowing in the stone beneath it and
/// an ember lifting off now and then.
struct ObsidianEmpty: View {
    let palette: KitPalette

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [palette.accent.opacity(0.14), .clear], center: .center, startRadius: 10, endRadius: 90))
                .frame(width: 180, height: 180)
            RisingEmbers(colours: [Color(nsColor: Obsidian.ember)], count: 3)
                .frame(width: 90, height: 130)
                .offset(y: -10)
            ObsidianShard(sheen: palette.accent, hot: true, period: 4)
                .frame(width: 86, height: 94)
                .modifier(Rocking())
            Ellipse()
                .fill(RadialGradient(colors: [Color(nsColor: Obsidian.ember).opacity(0.3), .clear], center: .center,
                                     startRadius: 0, endRadius: 40))
                .frame(width: 90, height: 14)
                .offset(y: 62)
        }
    }
}

/// Rocks a little about its centre, slowly, as if turned in the hand.
private struct Rocking: ViewModifier {
    @State private var turned = false

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(turned ? 14 : -14), axis: (x: 0.2, y: 1, z: 0), perspective: 0.6)
            .onAppear {
                guard !Motion.reduced else { return }
                withAnimation(.easeInOut(duration: 4.5).repeatForever(autoreverses: true)) { turned = true }
            }
    }
}
