import AppKit
import QuartzCore
import SwiftUI

/// The Dusk theme: the sky just after sunset, over a still lake.
///
/// Lavender into peach on a plum-indigo evening, rose between them, a thin
/// crescent moon with the old moon in its arms, the first stars and the odd
/// meteor — the same evening its wallpaper (lwp's `dusk`) paints. It stays as
/// quick and as quiet as the calm themes it grew out of, and everything that
/// moves moves the way an evening does: slowly, softly, now and then.
///
/// - Menus are a patch of that sky. They rise out of a line of afterglow
///   drawn along their foot like the moon over the horizon, a reflection
///   shimmering under them, and set back into it when they close. Inside,
///   the sky deepens toward the top and warms toward the foot, a crescent
///   moon rises in the top trailing corner, the stars come out one by one
///   and twinkle while it's open, and now and then a meteor crosses it.
/// - The frame is a hairline going from evening lavender at the top to
///   afterglow at the foot, the colours meeting round its top leading corner.
/// - The bar's foot runs from lavender through rose into peach; once every
///   `driftPeriod` a meteor falls along it and, just after, a light runs
///   round the focused window — on every display together, resting between.
/// - Fireflies and the odd star drift up after the pointer.
/// - Switching to it lets night fall across every display: the sky
///   deepens, the afterglow lies along the horizon, the moon rises, the stars
///   come out and a meteor falls, then it all lifts off the wallpaper.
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
    /// Moonlight: a warm white.
    static let moon = NSColor(red: 1, green: 0.95, blue: 0.90, alpha: 1)
    /// The plum of the sky between the night and the afterglow.
    static let plum = NSColor(red: 0.369, green: 0.247, blue: 0.471, alpha: 1)
    /// Deep indigo overhead.
    static let indigo = NSColor(red: 0.149, green: 0.114, blue: 0.290, alpha: 1)

    /// The kit's motion: quick, the smallest bounce.
    static let snap = Animation.spring(response: 0.22, dampingFraction: 0.8)
    /// Slower, for things that rise and set.
    static let rise = Animation.spring(response: 0.42, dampingFraction: 0.86)

    /// How often a meteor falls along the bar and a light runs round the
    /// focused window.
    static let driftPeriod: TimeInterval = 26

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
        let earthshine = CAShapeLayer()
        earthshine.frame = local
        earthshine.path = CGPath(ellipseIn: local.insetBy(dx: 0.4, dy: 0.4), transform: nil)
        earthshine.fillColor = accent.withAlphaComponent(0.16).cgColor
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

    /// A star of light: a soft dot, or for the bright ones the four-point
    /// twinkle, glowing.
    static func starLayer(size: CGFloat, colour: NSColor, bright: Bool) -> CALayer {
        let dot = CALayer()
        if bright {
            dot.bounds = CGRect(x: 0, y: 0, width: size * 4, height: size * 4)
            dot.contents = Arcane.twinkle
            dot.contentsGravity = .resizeAspect
            // tint the white twinkle
            let tint = CALayer()
            tint.frame = dot.bounds
            tint.backgroundColor = colour.cgColor
            let mask = CALayer()
            mask.frame = dot.bounds
            mask.contents = Arcane.twinkle
            tint.mask = mask
            dot.contents = nil
            dot.addSublayer(tint)
        } else {
            dot.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            dot.cornerRadius = size / 2
            dot.backgroundColor = colour.cgColor
            dot.shadowColor = colour.cgColor
            dot.shadowRadius = size * 1.2
            dot.shadowOpacity = 0.9
            dot.shadowOffset = .zero
            dot.shadowPath = CGPath(ellipseIn: dot.bounds, transform: nil)
        }
        return dot
    }

    /// A slow twinkle, forever, from `low` up to the star's own brightness.
    static func twinkle(_ layer: CALayer, period: Double, low: Float, offset: Double) {
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = layer.opacity
        pulse.toValue = layer.opacity * low
        pulse.duration = period / 2
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.beginTime = CACurrentMediaTime() + offset
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        pulse.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
        layer.add(pulse, forKey: "twinkle")
    }

    /// A meteor falling across `host` from `from` to `to`: a bright head and a
    /// tail of moonlight warming into the afterglow, gone in `duration`.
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
        tail.colors = [glow.withAlphaComponent(0).cgColor, rose.withAlphaComponent(0.35).cgColor,
                       moon.withAlphaComponent(0.95).cgColor]
        tail.locations = [0, 0.55, 1]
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

    /// After the pointer: fireflies drifting up — gold, the afterglow, a
    /// little lavender — fading as they go, and now and then a tiny star.
    static func fireflies(rate: Float, velocity: CGFloat, lifetime: Float, scale: CGFloat) -> [CAEmitterCell] {
        var cells = [(gold, Float(0.45)), (glow, Float(0.35)), (accent, Float(0.2))].map { colour, share in
            let cell = Arcane.cell(Arcane.mote, colour: colour, birthRate: rate * share, lifetime: lifetime,
                                   velocity: velocity, scale: scale)
            cell.emissionRange = .pi * 2
            cell.yAcceleration = velocity * 0.6
            cell.xAcceleration = 0
            cell.spin = 0
            cell.spinRange = 0
            cell.scaleSpeed = -scale * 0.08
            cell.alphaRange = 0.5
            cell.alphaSpeed = -0.85 / lifetime
            return cell
        }
        let star = Arcane.cell(Arcane.twinkle, colour: moon, birthRate: rate * 0.12, lifetime: lifetime * 0.7,
                               velocity: velocity * 0.5, scale: scale * 0.55)
        star.emissionRange = .pi * 2
        star.yAcceleration = velocity * 0.3
        star.spin = 0.4
        star.spinRange = 0.8
        star.alphaSpeed = -1 / (lifetime * 0.7)
        cells.append(star)
        return cells
    }

    /// A line of the theme's colours masked by a stroked path.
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

/// Over a Dusk menu: a patch of the evening sky. A hairline round it going
/// from lavender at the top through rose into the afterglow at its foot; the
/// sky deepening toward the top and warming toward the foot; a line of
/// afterglow on the horizon along its foot; a crescent moon in the top
/// trailing corner; and the first stars, which come out one by one as the
/// panel arrives and twinkle while it's open. Now and then a meteor crosses.
final class DuskChromeView: NSView, ThemeChrome {
    private let rim = Dusk.GradientLine(width: 1, colours: [
        Dusk.accent.withAlphaComponent(0.6), Dusk.rose.withAlphaComponent(0.32), Dusk.glow.withAlphaComponent(0.5),
    ], locations: [0, 0.55, 1], start: CGPoint(x: 0.5, y: 1), end: CGPoint(x: 0.5, y: 0))
    /// The sky over the panel: evening at the top, afterglow at the foot.
    private let sky = CAGradientLayer()
    private let skyMask = CAShapeLayer()
    /// The afterglow lying on the horizon, along the foot.
    private let horizon = Dusk.GradientLine(width: 1.5, colours: [
        Dusk.glow.withAlphaComponent(0), Dusk.rose.withAlphaComponent(0.8), Dusk.glow, Dusk.rose.withAlphaComponent(0.8),
        Dusk.glow.withAlphaComponent(0),
    ], locations: [0, 0.25, 0.5, 0.75, 1])
    /// The glow above the horizon line.
    private let afterglow = CAGradientLayer()
    private var moon: CALayer?
    private var stars: [(layer: CALayer, alpha: Float)] = []
    /// A layer the meteors fall in, clipped to the panel.
    private let night = CALayer()
    private let nightMask = CAShapeLayer()
    private var recurring: [Recurring] = []

    /// Where the stars sit from the top trailing corner: dx, dy, size, alpha,
    /// and whether it's one of the bright four-point ones.
    private static let starField: [(dx: CGFloat, dy: CGFloat, size: CGFloat, alpha: Float, bright: Bool)] = [
        (-58, -10, 2.4, 0.95, true), (-84, -20, 1.3, 0.55, false), (-108, -8, 1.6, 0.65, false),
        (-40, -32, 1.1, 0.45, false), (-134, -16, 1.2, 0.5, false), (-162, -7, 1.9, 0.75, true),
        (-190, -24, 1.0, 0.4, false), (-22, -44, 1.2, 0.4, false), (-226, -12, 1.3, 0.45, false),
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false

        sky.colors = [Dusk.accent.withAlphaComponent(0.11).cgColor, Dusk.plum.withAlphaComponent(0.06).cgColor,
                      Dusk.plum.withAlphaComponent(0).cgColor, Dusk.rose.withAlphaComponent(0.04).cgColor,
                      Dusk.glow.withAlphaComponent(0.11).cgColor]
        sky.locations = [0, 0.22, 0.55, 0.85, 1]
        sky.startPoint = CGPoint(x: 0.5, y: 1)
        sky.endPoint = CGPoint(x: 0.5, y: 0)
        skyMask.fillColor = NSColor.black.cgColor
        sky.mask = skyMask
        layer?.addSublayer(sky)

        afterglow.type = .radial
        afterglow.colors = [Dusk.glow.withAlphaComponent(0.22).cgColor, Dusk.rose.withAlphaComponent(0.08).cgColor,
                            Dusk.glow.withAlphaComponent(0).cgColor]
        afterglow.locations = [0, 0.45, 1]
        afterglow.startPoint = CGPoint(x: 0.5, y: 0)
        afterglow.endPoint = CGPoint(x: 1, y: 1)
        layer?.addSublayer(afterglow)

        nightMask.fillColor = NSColor.black.cgColor
        night.mask = nightMask
        layer?.addSublayer(night)

        for star in Self.starField {
            let colour = star.bright ? Dusk.moon : star.size > 1.5 ? Dusk.accent.blended(withFraction: 0.5, of: Dusk.moon)!
                : Dusk.ink
            let dot = Dusk.starLayer(size: star.size, colour: colour, bright: star.bright)
            dot.opacity = star.alpha
            night.addSublayer(dot)
            stars.append((dot, star.alpha))
        }
        let moon = Dusk.moonLayer(CGRect(x: 0, y: 0, width: 13, height: 13))
        night.addSublayer(moon)
        self.moon = moon

        layer?.addSublayer(rim.layer)
        layer?.addSublayer(horizon.layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func fit(size: NSSize, style: PanelStyle?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let bounds = CGRect(origin: .zero, size: size)
        let inner = bounds.insetBy(dx: 0.5, dy: 0.5)
        let edge = style.map { PanelGeometry.path(in: inner, style: $0) } ?? CGPath(rect: inner, transform: nil)
        rim.fit(bounds, path: edge)
        sky.frame = bounds
        skyMask.frame = bounds
        skyMask.path = edge
        night.frame = bounds
        nightMask.frame = bounds
        nightMask.path = edge

        let roomy = size.width >= 220 && size.height >= 90
        for (star, place) in zip(stars, Self.starField) {
            star.layer.position = CGPoint(x: bounds.maxX + place.dx, y: bounds.maxY + place.dy)
            star.layer.isHidden = !roomy || -place.dx > size.width * 0.7
        }
        moon?.position = CGPoint(x: bounds.maxX - 24, y: bounds.maxY - 20)
        moon?.isHidden = !roomy

        // the horizon: most of the foot, just inside it
        let span = min(size.width - 24, max(80, size.width * 0.8))
        let line = CGMutablePath()
        line.move(to: CGPoint(x: 0, y: 2.5))
        line.addLine(to: CGPoint(x: span, y: 2.5))
        horizon.fit(CGRect(x: bounds.midX - span / 2, y: 0, width: span, height: 5), path: line)
        let glowHeight = min(54, size.height * 0.35)
        afterglow.frame = CGRect(x: bounds.midX - span * 0.6, y: -glowHeight * 0.2, width: span * 1.2,
                                 height: glowHeight * 1.2)
        afterglow.mask = {
            let mask = CAShapeLayer()
            mask.frame = CGRect(origin: .zero, size: afterglow.frame.size)
            mask.path = edge.copy(using: [CGAffineTransform(translationX: -afterglow.frame.minX,
                                                             y: -afterglow.frame.minY)])
            return mask
        }()
    }

    func powerOn() {
        horizon.layer.removeAllAnimations()
        guard !Motion.reduced else { return }
        let now = CACurrentMediaTime()
        let ease = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)

        // the horizon draws out from the middle
        let grow = CABasicAnimation(keyPath: "transform.scale.x")
        grow.fromValue = 0.05
        grow.toValue = 1
        grow.duration = 0.3
        grow.beginTime = now
        grow.fillMode = .backwards
        grow.timingFunction = ease
        horizon.layer.add(grow, forKey: "grow")
        let swell = CAKeyframeAnimation(keyPath: "opacity")
        swell.values = [0, 1, 0.7, 1]
        swell.keyTimes = [0, 0.3, 0.6, 1]
        swell.duration = 0.6
        swell.beginTime = now
        swell.fillMode = .backwards
        afterglow.add(swell, forKey: "swell")

        // the moon rises into its corner
        if let moon, !moon.isHidden {
            let up = CABasicAnimation(keyPath: "transform.translation.y")
            up.fromValue = -10
            up.toValue = 0
            up.duration = 0.7
            up.beginTime = now + 0.05
            up.fillMode = .backwards
            up.timingFunction = ease
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.45
            fade.beginTime = now + 0.05
            fade.fillMode = .backwards
            moon.add(up, forKey: "rise")
            moon.add(fade, forKey: "fade")
        }

        // the stars come out one by one, the brightest first, then twinkle
        let order = stars.indices.sorted { stars[$0].alpha > stars[$1].alpha }
        for (rank, index) in order.enumerated() {
            let star = stars[index]
            guard !star.layer.isHidden else { continue }
            star.layer.removeAllAnimations()
            let delay = 0.12 + Double(rank) * 0.06
            let out = CAKeyframeAnimation(keyPath: "opacity")
            out.values = [0, min(1, star.alpha * 1.3), star.alpha]
            out.keyTimes = [0, 0.45, 1]
            out.duration = 0.5
            out.beginTime = now + delay
            out.fillMode = .backwards
            out.timingFunction = CAMediaTimingFunction(name: .easeOut)
            star.layer.add(out, forKey: "out")
            let period = 2.4 + Double((index * 7) % 5) * 0.55
            Dusk.twinkle(star.layer, period: period, low: 0.35, offset: delay + 0.5)
        }

        // a meteor across the sky, now and then
        recurring = []
        if Double.random(in: 0..<1) < 0.45 { fallingStar(delay: 0.5) }
        recurring = [Recurring(every: 9, after: 9) { [weak self] in
            if Double.random(in: 0..<1) < 0.4 { self?.fallingStar(delay: 0) }
        }]
    }

    func powerOff() {
        recurring = []
        guard !Motion.reduced else { return }
        // the afterglow brightens as the panel sets into it
        let flare = CABasicAnimation(keyPath: "opacity")
        flare.fromValue = 1
        flare.toValue = 1.6
        flare.duration = 0.12
        afterglow.add(flare, forKey: "set")
    }

    private func fallingStar(delay: Double) {
        let b = night.bounds
        guard b.width > 220, b.height > 90, window != nil else { return }
        let fromX = b.maxX - CGFloat.random(in: 40...min(240, b.width * 0.6))
        let from = CGPoint(x: fromX, y: b.maxY - CGFloat.random(in: 6...22))
        let travel = CGFloat.random(in: 90...150)
        let to = CGPoint(x: from.x - travel, y: from.y - travel * 0.42)
        Dusk.meteor(in: night, from: from, to: to, length: 56, width: 1.1, duration: 0.75, delay: delay)
    }
}

// MARK: - the frame

/// Over the frame, per display: a hairline round the opening going from
/// evening lavender at the top into the afterglow at its foot, a brighter
/// stroke of the two colours round its top leading corner, and the
/// afterglow lying brighter along the middle of its foot. Nothing moves.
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
            Dusk.accent.withAlphaComponent(0.22), Dusk.plum.withAlphaComponent(0.3), Dusk.rose.withAlphaComponent(0.2),
            Dusk.glow.withAlphaComponent(0.3),
        ], locations: [0, 0.4, 0.8, 1], start: CGPoint(x: 0.5, y: 1), end: CGPoint(x: 0.5, y: 0))
        edge.fit(bounds, path: outline)
        root.layer?.addSublayer(edge.layer)

        // the afterglow along the foot, brightest in the middle
        let foot = CGMutablePath()
        foot.move(to: CGPoint(x: opening.minX + radius, y: opening.minY))
        foot.addLine(to: CGPoint(x: opening.maxX - radius, y: opening.minY))
        let horizon = Dusk.GradientLine(width: 1.5, colours: [
            Dusk.glow.withAlphaComponent(0), Dusk.rose.withAlphaComponent(0.45), Dusk.glow.withAlphaComponent(0.7),
            Dusk.rose.withAlphaComponent(0.45), Dusk.glow.withAlphaComponent(0),
        ], locations: [0, 0.3, 0.5, 0.7, 1])
        horizon.fit(bounds, path: foot)
        root.layer?.addSublayer(horizon.layer)

        // the corner: down the side and along the top, colour fading out at
        // both ends
        let arm: CGFloat = 90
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
    }
}

// MARK: - the bar

/// Along the bar's foot: lavender through rose into the afterglow, fading
/// out; a meteor falling along it now and then.
struct DuskBarTrim: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DuskBarTrimView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class DuskBarTrimView: NSView {
    private let line = CAGradientLayer()
    private var recurring: [Recurring] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        line.colors = [Dusk.accent.withAlphaComponent(0.65).cgColor, Dusk.rose.withAlphaComponent(0.5).cgColor,
                       Dusk.glow.withAlphaComponent(0.45).cgColor, Dusk.glow.withAlphaComponent(0).cgColor]
        line.locations = [0, 0.25, 0.5, 1]
        line.startPoint = CGPoint(x: 0, y: 0.5)
        line.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(line)

        // a beat before the focused window's light, in step on every display
        let period = Dusk.driftPeriod
        recurring = [Recurring(every: period, after: Recurring.untilNext(period)) { [weak self] in self?.fall() }]
    }

    private func fall() {
        guard let layer, bounds.width > 120, window != nil else { return }
        let length = min(220, bounds.width * 0.14)
        let y: CGFloat = 1
        Dusk.meteor(in: layer, from: CGPoint(x: -4, y: y + 3), to: CGPoint(x: bounds.width * 0.75, y: y),
                    length: length, width: 1.3, duration: 2.4)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1)
        CATransaction.commit()
    }
}

// MARK: - switching in

/// Switching to Dusk lets night fall across every display: the sky deepens
/// from the top, the afterglow lies along the horizon, the crescent moon
/// rises, the stars come out a few at a time and a meteor falls — then it
/// all lifts off the wallpaper. About two seconds. `kshell trigger dusk_fall`
/// plays it again.
enum DuskFall {
    private static var panels: [NSPanel] = []

    static func play() {
        guard panels.isEmpty, !Motion.reduced else { return }
        let total = 2.1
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
                     delay: Double = 0) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values
            a.keyTimes = times
            a.duration = duration
            a.beginTime = now + delay
            a.fillMode = .both
            a.isRemovedOnCompletion = false
            a.calculationMode = .cubic
            root.addSublayer(layer)
            layer.add(a, forKey: key)
        }

        // the evening falling: deep at the top, warm at the horizon
        let veil = CAGradientLayer()
        veil.frame = bounds
        veil.colors = [Dusk.ground.withAlphaComponent(0.62).cgColor, Dusk.indigo.withAlphaComponent(0.5).cgColor,
                       Dusk.plum.withAlphaComponent(0.36).cgColor, Dusk.rose.withAlphaComponent(0.26).cgColor,
                       Dusk.glow.withAlphaComponent(0.34).cgColor, Dusk.ground.withAlphaComponent(0.4).cgColor]
        veil.locations = [0, 0.3, 0.55, 0.72, 0.8, 1]
        veil.startPoint = CGPoint(x: 0.5, y: 1)
        veil.endPoint = CGPoint(x: 0.5, y: 0)
        veil.opacity = 0
        animate(veil, "opacity", values: [0, 1, 1, 0], times: [0, 0.2, 0.65, 1], duration: total)
        let descend = CABasicAnimation(keyPath: "transform.translation.y")
        descend.fromValue = bounds.height * 0.25
        descend.toValue = 0
        descend.duration = total * 0.45
        descend.beginTime = now
        descend.fillMode = .both
        descend.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
        veil.add(descend, forKey: "descend")

        // the afterglow on the horizon, a fifth of the way up
        let horizonY = bounds.height * 0.2
        let glow = CAGradientLayer()
        glow.type = .radial
        glow.frame = CGRect(x: -bounds.width * 0.1, y: horizonY - bounds.height * 0.18, width: bounds.width * 1.2,
                            height: bounds.height * 0.36)
        glow.colors = [Dusk.glow.withAlphaComponent(0.5).cgColor, Dusk.rose.withAlphaComponent(0.2).cgColor,
                       Dusk.glow.withAlphaComponent(0).cgColor]
        glow.locations = [0, 0.4, 1]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.opacity = 0
        animate(glow, "opacity", values: [0, 1, 0.8, 0], times: [0, 0.25, 0.6, 1], duration: total, delay: 0.05)

        let line = Dusk.GradientLine(width: 2, colours: [
            Dusk.glow.withAlphaComponent(0), Dusk.rose, Dusk.moon, Dusk.rose, Dusk.glow.withAlphaComponent(0),
        ], locations: [0, 0.3, 0.5, 0.7, 1])
        let linePath = CGMutablePath()
        linePath.move(to: CGPoint(x: 0, y: 2))
        linePath.addLine(to: CGPoint(x: bounds.width, y: 2))
        line.fit(CGRect(x: 0, y: horizonY - 2, width: bounds.width, height: 4), path: linePath)
        line.layer.opacity = 0
        animate(line.layer, "opacity", values: [0, 1, 0.8, 0], times: [0, 0.15, 0.55, 1], duration: total * 0.85,
                delay: 0.05)
        let draw = CABasicAnimation(keyPath: "transform.scale.x")
        draw.fromValue = 0.02
        draw.toValue = 1
        draw.duration = 0.6
        draw.beginTime = now + 0.05
        draw.fillMode = .both
        draw.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        line.layer.add(draw, forKey: "draw")

        // the moon rises in the upper trailing sky
        let moonSize = min(64, bounds.height * 0.07)
        let moon = Dusk.moonLayer(CGRect(x: bounds.width * 0.76, y: bounds.height * 0.7, width: moonSize,
                                         height: moonSize))
        moon.opacity = 0
        animate(moon, "opacity", values: [0, 1, 1, 0], times: [0, 0.3, 0.75, 1], duration: total - 0.2, delay: 0.2)
        let rise = CABasicAnimation(keyPath: "transform.translation.y")
        rise.fromValue = -moonSize * 1.2
        rise.toValue = 0
        rise.duration = 1.1
        rise.beginTime = now + 0.2
        rise.fillMode = .both
        rise.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
        moon.add(rise, forKey: "rise")

        // the stars: a few at a time, over the upper sky
        var rng = SystemRandomNumberGenerator()
        for index in 0..<46 {
            let bright = index % 9 == 0
            let size: CGFloat = bright ? 2.4 : CGFloat.random(in: 1...2.1, using: &rng)
            let colour = index % 5 == 0 ? Dusk.glow.blended(withFraction: 0.5, of: Dusk.moon)!
                : index % 3 == 0 ? Dusk.accent.blended(withFraction: 0.6, of: Dusk.moon)! : Dusk.moon
            let star = Dusk.starLayer(size: size, colour: colour, bright: bright)
            star.position = CGPoint(x: CGFloat.random(in: 0...bounds.width, using: &rng),
                                    y: bounds.height * CGFloat.random(in: 0.38...0.98, using: &rng))
            star.opacity = 0
            let delay = 0.25 + Double.random(in: 0...0.75, using: &rng)
            let peak = Float.random(in: 0.55...1, using: &rng)
            animate(star, "opacity", values: [0, peak, peak * 0.5, peak, 0], times: [0, 0.2, 0.45, 0.65, 1],
                    duration: total - delay, delay: delay)
        }

        // and a meteor falls across the upper sky
        let from = CGPoint(x: bounds.width * CGFloat.random(in: 0.55...0.8, using: &rng), y: bounds.height * 0.9)
        Dusk.meteor(in: root, from: from, to: CGPoint(x: from.x - bounds.width * 0.28, y: from.y - bounds.height * 0.2),
                    length: min(260, bounds.width * 0.16), width: 2, duration: 0.9, delay: 0.75)
    }
}

// MARK: - the kit's shapes

/// A crescent: the lit limb toward the trailing side and up.
struct CrescentShape: Shape {
    var thickness: CGFloat = 0.34

    func path(in rect: CGRect) -> Path {
        // SwiftUI's y runs down: draw in a flipped space so it lies the same
        // way as the layers' moon
        let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rect.minY * 2 + rect.height)
        return Path(Dusk.crescent(in: rect, thickness: thickness).copy(using: [flip]) ?? CGPath(rect: rect, transform: nil))
    }
}

/// A four-point star.
struct DuskStarShape: Shape {
    var waist: CGFloat = 0.22

    func path(in rect: CGRect) -> Path {
        Path(Dusk.star(centre: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
                       waist: waist))
    }
}

/// A star that twinkles slowly while it's on screen.
struct DuskTwinkle: View {
    var colour: Color = Color(nsColor: Dusk.moon)
    var size: CGFloat = 8
    var period: Double = 2.6
    var live = true

    @State private var dim = false

    var body: some View {
        DuskStarShape()
            .fill(colour)
            .frame(width: size, height: size)
            .shadow(color: colour.opacity(0.9), radius: size * 0.4)
            .opacity(dim ? 0.35 : 1)
            .scaleEffect(dim ? 0.78 : 1)
            .onAppear {
                guard live, !Motion.reduced else { return }
                withAnimation(.easeInOut(duration: period / 2).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

/// A small moon: the old moon faint in its arms, the crescent lit.
struct DuskMoon: View {
    let size: CGFloat
    var palette: KitPalette?

    var body: some View {
        ZStack {
            Circle().fill((palette?.accent ?? Color(nsColor: Dusk.accent)).opacity(0.16))
            CrescentShape()
                .fill(Color(nsColor: Dusk.moon))
                .shadow(color: (palette?.highlight ?? Color(nsColor: Dusk.glow)).opacity(0.8), radius: size * 0.3)
        }
        .frame(width: size, height: size)
    }
}

/// A short capsule going from lavender through rose into the afterglow.
struct DuskDash: View {
    let palette: KitPalette
    var width: CGFloat = 18
    var height: CGFloat = 2

    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: [palette.accent, Color(nsColor: Dusk.rose), palette.highlight],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(width: width, height: height)
    }
}

/// The evening as a fill: lavender at the top through rose into the
/// afterglow at the foot.
private func duskSky(_ palette: KitPalette, _ alpha: (top: Double, mid: Double, foot: Double)) -> LinearGradient {
    LinearGradient(colors: [palette.accent.opacity(alpha.top), Color(nsColor: Dusk.rose).opacity(alpha.mid),
                            palette.highlight.opacity(alpha.foot)],
                   startPoint: .top, endPoint: .bottom)
}

// MARK: - the kit

/// The header: the icon on a tile of evening sky, a star on its corner; the
/// title in rounded semibold; a faint rule under it all, the evening's
/// colours drawn out at its start with a star at the end.
struct DuskHeader<Trailing: View>: View {
    let icon: String
    let title: String
    var subtitle: String?
    let palette: KitPalette
    let trailing: Trailing

    @State private var arrived = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(duskSky(palette, (0.3, 0.16, 0.22)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(LinearGradient(colors: [palette.accent.opacity(0.5), palette.highlight.opacity(0.35)],
                                               startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .overlay {
                        Image(systemName: icon)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(LinearGradient(colors: [Color(nsColor: Dusk.moon), palette.accent],
                                                            startPoint: .top, endPoint: .bottom))
                    }
                DuskTwinkle(size: 7, period: 3.2)
                    .offset(x: 3, y: -3)
                    .opacity(arrived ? 1 : 0)
            }
            .frame(width: 34, height: 34)
            .scaleEffect(arrived ? 1 : 0.85)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundColor(palette.foreground)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(palette.dim)
                        .contentTransition(.numericText())
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 11)
        .overlay(alignment: .bottom) {
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(LinearGradient(colors: [palette.foreground.opacity(0.1), palette.foreground.opacity(0.03)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(height: 1)
                HStack(spacing: 4) {
                    DuskDash(palette: palette, width: arrived ? 30 : 0)
                    DuskStarShape()
                        .fill(palette.highlight)
                        .frame(width: 5, height: 5)
                        .opacity(arrived ? 1 : 0)
                }
            }
            .frame(height: 5)
            .padding(.horizontal, 16)
        }
        .offset(y: arrived ? 0 : 5)
        .opacity(arrived ? 1 : 0)
        .onAppear {
            guard !Motion.reduced else {
                arrived = true
                return
            }
            withAnimation(Dusk.snap.delay(0.04)) { arrived = true }
        }
    }
}

/// The armed row: a soft pill washed in lavender warming toward the
/// afterglow, gliding row to row, the afterglow lying along its foot.
struct DuskCard: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let palette: KitPalette
    let highlight: Namespace.ID

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.foreground.opacity(hovered ? 0.05 : 0))
                    if selected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(LinearGradient(colors: [palette.accent.opacity(0.24),
                                                          Color(nsColor: Dusk.rose).opacity(0.1),
                                                          palette.highlight.opacity(0.08)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(LinearGradient(colors: [palette.accent.opacity(0.35),
                                                                palette.highlight.opacity(0.22)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
                            .overlay(alignment: .bottom) {
                                Capsule()
                                    .fill(LinearGradient(colors: [palette.highlight.opacity(0),
                                                                  palette.highlight.opacity(0.75),
                                                                  palette.highlight.opacity(0)],
                                                         startPoint: .leading, endPoint: .trailing))
                                    .frame(height: 1)
                                    .padding(.horizontal, 18)
                                    .shadow(color: palette.highlight.opacity(0.6), radius: 3)
                            }
                            .matchedGeometryEffect(id: "kit-armed", in: highlight)
                    }
                }
            }
            .animation(Dusk.snap, value: selected)
            .animation(.easeOut(duration: 0.08), value: hovered)
    }
}

/// The icon on a soft tile: quiet at rest; live, a tile of the evening sky.
struct DuskIconBubble: View {
    let symbol: String
    let active: Bool
    let palette: KitPalette
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(active ? AnyShapeStyle(duskSky(palette, (1, 0.9, 1)))
                             : AnyShapeStyle(palette.accent.opacity(0.1)))
                .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .stroke(palette.accent.opacity(active ? 0 : 0.25), lineWidth: 1))
                .shadow(color: palette.highlight.opacity(active ? 0.35 : 0), radius: 6, y: 2)
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundColor(active ? Color(nsColor: Dusk.ground) : palette.foreground.opacity(0.85))
        }
        .frame(width: size, height: size)
        .scaleEffect(active ? 1 : 0.96)
        .frame(width: size + 8, height: size + 8)
        .animation(Dusk.snap, value: active)
    }
}

/// The toggle: a capsule of the evening while on; its knob a moon — a thin
/// crescent while off, full and glowing while on.
struct DuskToggle: View {
    let isOn: Bool
    let travelling: Bool
    let palette: KitPalette

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn
                      ? AnyShapeStyle(LinearGradient(colors: [palette.accent, Color(nsColor: Dusk.rose), palette.highlight],
                                                     startPoint: .leading, endPoint: .trailing))
                      : AnyShapeStyle(palette.foreground.opacity(0.12)))
            ZStack {
                Circle()
                    .fill(isOn ? Color(nsColor: Dusk.moon) : palette.foreground.opacity(0.1))
                    .shadow(color: Color(nsColor: Dusk.moon).opacity(isOn ? 0.8 : 0), radius: 4)
                CrescentShape(thickness: 0.4)
                    .fill(palette.foreground.opacity(0.8))
                    .opacity(isOn ? 0 : 1)
            }
            .frame(width: travelling ? 19 : 15, height: 15)
            .padding(.horizontal, 3)
        }
        .frame(width: 40, height: 21)
        .contentShape(Capsule())
        .animation(Dusk.snap, value: isOn)
        .animation(Dusk.snap, value: travelling)
    }
}

/// A status word in a soft capsule, a star beside it while lit.
struct DuskPill: View {
    let text: String
    let lit: Bool
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle()
                    .fill(palette.dim.opacity(0.6))
                    .frame(width: 5, height: 5)
                    .opacity(lit ? 0 : 1)
                DuskStarShape()
                    .fill(palette.highlight)
                    .frame(width: 9, height: 9)
                    .shadow(color: palette.highlight.opacity(0.8), radius: 3)
                    .scaleEffect(lit ? 1 : 0.2)
                    .opacity(lit ? 1 : 0)
            }
            .frame(width: 9, height: 9)
            Text(text)
                .font(.system(size: 10, weight: .medium, design: .rounded))
        }
        .foregroundColor(lit ? palette.foreground : palette.dim)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(lit ? AnyShapeStyle(LinearGradient(colors: [palette.accent.opacity(0.2),
                                                                                palette.highlight.opacity(0.12)],
                                                                       startPoint: .leading, endPoint: .trailing))
                                       : AnyShapeStyle(palette.foreground.opacity(0.06))))
        .animation(Dusk.snap, value: lit)
    }
}

/// Keys on soft caps tinted from the text colour, labels quiet beside them.
struct DuskHints: View {
    let hints: [(key: String, label: String)]
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                HStack(spacing: 5) {
                    Text(hint.key)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundColor(palette.foreground.opacity(0.9))
                        .padding(.horizontal, 6)
                        .frame(minWidth: 20, minHeight: 19)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(palette.foreground.opacity(0.08))
                                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(LinearGradient(colors: [palette.accent.opacity(0.3),
                                                                    palette.highlight.opacity(0.2)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
                        )
                    Text(hint.label)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(palette.dim)
                }
            }
        }
        .lineLimit(1)
    }
}

/// The empty state: a crescent moon over two soft hills, a few stars out.
struct DuskEmpty: View {
    let palette: KitPalette

    var body: some View {
        ZStack {
            Ellipse().fill(palette.accent.opacity(0.13)).frame(width: 130, height: 46).offset(x: -18, y: 34)
            Ellipse().fill(palette.highlight.opacity(0.12)).frame(width: 110, height: 38).offset(x: 26, y: 40)
            DuskMoon(size: 38, palette: palette).offset(x: 14, y: -14)
            DuskTwinkle(size: 8, period: 2.8).offset(x: -34, y: -26)
            DuskTwinkle(colour: palette.highlight, size: 5, period: 3.6).offset(x: -10, y: -40)
            DuskTwinkle(colour: palette.accent, size: 5, period: 2.2).offset(x: 46, y: 6)
        }
        .frame(width: 140, height: 110)
    }
}

/// The theme picker's lettering: the name in rounded semibold, the evening's
/// colours drawn under it and a star coming out at their end while it's armed.
struct DuskName: View {
    let name: String
    let accent: Color
    let highlight: Color
    let foreground: Color
    let open: Bool

    @State private var drawn = false

    var body: some View {
        HStack(spacing: 6) {
            Text(name)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(LinearGradient(colors: open ? [foreground, accent, highlight] : [foreground, foreground],
                                                startPoint: .leading, endPoint: .trailing))
            CrescentShape()
                .fill(open ? Color(nsColor: Dusk.moon) : foreground.opacity(0.5))
                .frame(width: 10, height: 10)
                .shadow(color: highlight.opacity(open ? 0.8 : 0), radius: 3)
        }
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 3) {
                Capsule()
                    .fill(LinearGradient(colors: [accent, Color(nsColor: Dusk.rose), highlight],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: drawn ? 28 : 0, height: 2)
                DuskStarShape()
                    .fill(highlight)
                    .frame(width: 5, height: 5)
                    .opacity(drawn ? 1 : 0)
            }
            .offset(y: 5)
        }
        .onAppear {
            guard open else { return }
            if Motion.reduced { drawn = true } else { withAnimation(Dusk.snap.delay(0.05)) { drawn = true } }
        }
    }
}
