import AppKit
import CoreGraphics
import SwiftUI

/// Which side of a panel sits against the frame's inner edge.
public enum PanelAttachment: Equatable, Sendable {
    case none
    case top
    case bottom
    case leading
    case trailing
}

public extension OverlayEdge {
    /// The side of a panel that ends up against the frame when it is anchored to
    /// this screen edge.
    var attachment: PanelAttachment {
        switch self {
        case .top: return .top
        case .bottom: return .bottom
        case .leading: return .leading
        case .trailing: return .trailing
        }
    }
}

/// A panel's outline: which corners are rounded the usual (convex) way, and
/// which curve *into* the frame so the panel reads as attached to it.
public struct PanelStyle: Equatable, Sendable {
    public var radius: CGFloat
    /// How far the concave corners reach into the frame.
    public var filletRadius: CGFloat
    /// The side sitting against the frame, if any.
    public var attachment: PanelAttachment
    /// Neon: cut the free corners off straight instead of rounding them — the
    /// corner leading away from the frame by this much, the other by under half
    /// — and meet the frame with straight flanges instead of curved fillets.
    /// 0 is the usual rounded panel.
    public var cut: CGFloat
    /// Arcane: scoop the free corners out — a concave quarter-circle of this
    /// radius, like an ornate charm — instead of rounding them. The corners
    /// that meet the frame keep their curved fillets. 0 is the usual panel.
    public var notch: CGFloat
    /// Stark: a HUD readout — the free corners chamfered by this much, evenly,
    /// and a raised tab in the middle of the edge furthest from the frame;
    /// straight flanges where it meets the frame. 0 is the usual panel.
    public var hud: CGFloat
    /// How much of the panel is there, 0…1, as interlaced scanlines: below 1
    /// the outline is cut into horizontal bands that thin toward nothing — a
    /// hologram resolving or derezzing. 1 is solid.
    public var interlace: CGFloat
    /// Eclipse: a crescent bitten out of the big free corner (see `bigCut`)
    /// by a moon of this radius sitting just past it. 0 is no bite.
    public var bite: CGFloat
    /// Eclipse: how far the moon has slid across the panel, 0…1 — at 1 it
    /// covers the panel entirely, at 0 it has gone. Coming from (and leaving
    /// toward) the bitten corner, so the panel waxes and wanes like the sun
    /// behind it.
    public var shade: CGFloat
    /// Abyss: the far edge (the one away from the frame) rolls in a wave this
    /// many points deep. 0 is a straight edge.
    public var ripple: CGFloat
    /// Abyss: where along its cycle the wave is, in radians.
    public var ripplePhase: CGFloat
    /// Forge: each free corner cut in a two-step notch this big, like a
    /// machined plate. 0 is the usual panel.
    public var step: CGFloat
    /// Forge: the far edge runs molten — slumping into the panel in uneven
    /// lobes this many points deep — as it melts away. 0 is a solid edge.
    public var molten: CGFloat
    /// Forge: where the molten edge's lobes are in their churn, in radians.
    public var moltenPhase: CGFloat
    /// Frost: each free corner cut in two facets this big, like a cut gem.
    /// 0 is the usual panel.
    public var facet: CGFloat
    /// Frost: how much of the panel has frozen over, 0…1, as a front of ice
    /// crystals growing out of the big free corner. 1 is all of it.
    public var freeze: CGFloat
    /// Frost: the panel cracking apart, 0…1 — cracks running out from an
    /// impact point widen into gaps until nothing is left. 0 is whole.
    public var shatter: CGFloat
    /// Phosphor: the edges bow outward this many points at their middle, the
    /// way the glass of a cathode-ray tube does. 0 is flat.
    public var bulge: CGFloat
    /// Sakura: a notch this deep in the middle of the far edge, the cleft at
    /// the tip of a cherry petal. 0 is a straight edge.
    public var petal: CGFloat
    /// Tempest: a lightning-bolt fracture this deep cut into the far edge,
    /// toward the big corner. 0 is a straight edge.
    public var bolt: CGFloat
    /// Obsidian: each free corner knapped away in a curved, shell-like
    /// scoop this big, the big corner's with flake scars running on along
    /// the far edge — glass broken the way volcanic glass breaks. 0 is the
    /// usual panel.
    public var fracture: CGFloat
    /// Solitude: square corners, the big one folded back in a single
    /// 45-degree bevel this big — a sheet of slate with one corner turned.
    /// 0 is the usual panel.
    public var fold: CGFloat
    /// Dusk: the far edge (the one away from the frame) bows outward this
    /// many points at its middle, the curve of a planet's horizon seen from
    /// orbit. 0 is a straight edge.
    public var limb: CGFloat
    /// Dusk: how much of the panel is there, 0…1, as a disc growing out of
    /// its middle — a portal opening. 1 is all of it.
    public var iris: CGFloat
    /// Dusk's bar: each end narrows to a thin neck and finishes in a
    /// four-point star this big (its horizontal radius), so the bar reads as
    /// a beam of light strung between two stars. 0 is the usual panel.
    public var spike: CGFloat
    /// Astral: the edges sit this many points in from the panel's rectangle
    /// and sweep out to it at the corners, each drawn to a sharp tip — a
    /// four-point star stretched round a menu. Free panels only; one
    /// fastened to the frame is rounded as usual. 0 is the usual panel.
    public var flare: CGFloat
    /// Astral: how much of the panel is there, 0…1, as a four-point star
    /// swelling out of its middle. 1 is all of it.
    public var sparkle: CGFloat

    public init(
        radius: CGFloat = SheetShape.defaultRadius,
        filletRadius: CGFloat = 22,
        attachment: PanelAttachment = .none,
        cut: CGFloat = 0,
        notch: CGFloat = 0,
        hud: CGFloat = 0,
        interlace: CGFloat = 1,
        bite: CGFloat = 0,
        shade: CGFloat = 0,
        ripple: CGFloat = 0,
        ripplePhase: CGFloat = 0,
        step: CGFloat = 0,
        molten: CGFloat = 0,
        moltenPhase: CGFloat = 0,
        facet: CGFloat = 0,
        freeze: CGFloat = 1,
        shatter: CGFloat = 0,
        bulge: CGFloat = 0,
        petal: CGFloat = 0,
        bolt: CGFloat = 0,
        fracture: CGFloat = 0,
        fold: CGFloat = 0,
        limb: CGFloat = 0,
        iris: CGFloat = 1,
        spike: CGFloat = 0,
        flare: CGFloat = 0,
        sparkle: CGFloat = 1
    ) {
        self.radius = radius
        self.filletRadius = filletRadius
        self.attachment = attachment
        self.cut = cut
        self.notch = notch
        self.hud = hud
        self.interlace = interlace
        self.bite = bite
        self.shade = shade
        self.ripple = ripple
        self.ripplePhase = ripplePhase
        self.step = step
        self.molten = molten
        self.moltenPhase = moltenPhase
        self.facet = facet
        self.freeze = freeze
        self.shatter = shatter
        self.bulge = bulge
        self.petal = petal
        self.bolt = bolt
        self.fracture = fracture
        self.fold = fold
        self.limb = limb
        self.iris = iris
        self.spike = spike
        self.flare = flare
        self.sparkle = sparkle
    }

    /// The big cut's corner: the one a reader's eye lands on first. The other
    /// free corner gets the small cut.
    var bigCut: SheetShape.Corners {
        switch attachment {
        case .none, .bottom: return .topLeading
        case .top: return .bottomTrailing
        case .leading: return .topTrailing
        case .trailing: return .topLeading
        }
    }

    /// Corners rounded convexly: everything except the attached side.
    public var convexCorners: SheetShape.Corners {
        switch attachment {
        case .none: return .all
        case .top: return .bottom
        case .bottom: return .top
        case .leading: return .trailing
        case .trailing: return .leading
        }
    }

    /// The corners on the attached side, which get a concave fillet.
    public var filletCorners: SheetShape.Corners {
        switch attachment {
        case .none: return []
        case .top: return .top
        case .bottom: return .bottom
        case .leading: return .leading
        case .trailing: return .trailing
        }
    }
}

/// The panel's outline as a path.
///
/// Built in AppKit's coordinates (y grows upward, so the visual top is `maxY`);
/// `PanelShape` mirrors it for SwiftUI. Each fillet is the little wedge between
/// the panel's edge and the frame's edge, bounded by an arc tangent to both, so
/// the panel's material flows into the frame instead of stopping at a corner.
public enum PanelGeometry {
    public static func path(in rect: CGRect, style: PanelStyle) -> CGPath {
        guard style.shade <= 0.001 else { return shaded(in: rect, style: style) }
        guard style.shatter <= 0.001 else { return shattered(in: rect, style: style) }
        guard style.freeze >= 0.999 else { return frozen(in: rect, style: style) }
        guard style.iris >= 0.999 else { return irised(in: rect, style: style) }
        guard style.sparkle >= 0.999 else { return sparkled(in: rect, style: style) }
        guard style.interlace < 1 else { return solidPath(in: rect, style: style) }
        // A hologram resolving: the outline, kept only where the scanlines are.
        guard style.interlace > 0.002, rect.width > 0, rect.height > 0 else { return CGMutablePath() }
        var solid = style
        solid.interlace = 1
        let outline = solidPath(in: rect, style: solid)
        let pitch: CGFloat = 5
        let band = pitch * min(1, style.interlace)
        let bands = CGMutablePath()
        let bounds = outline.boundingBox
        var y = bounds.minY
        while y < bounds.maxY {
            bands.addRect(CGRect(x: bounds.minX, y: y, width: bounds.width, height: band))
            y += pitch
        }
        return outline.intersection(bands)
    }

    /// The Eclipse moon: a disc sliding along the diagonal through the bitten
    /// corner. At `shade` 1 it sits on the panel's centre and covers all of
    /// it; at 0 it has slid clear past the corner. `nil` when it isn't there.
    public static func moon(in rect: CGRect, style: PanelStyle) -> (centre: CGPoint, radius: CGFloat)? {
        guard style.shade > 0.001, rect.width > 0, rect.height > 0 else { return nil }
        let half = hypot(rect.width, rect.height) / 2
        let radius = half * 1.08
        let out = diagonal(of: style.bigCut, in: rect)
        let distance = (1 - min(1, style.shade)) * (half + radius)
        return (CGPoint(x: rect.midX + out.x * distance, y: rect.midY + out.y * distance), radius)
    }

    /// The resting bite's moon: just past the big free corner, so it takes a
    /// crescent out of it. `nil` when the style has no bite.
    public static func biteMoon(in rect: CGRect, style: PanelStyle) -> (centre: CGPoint, radius: CGFloat)? {
        let limit = min(rect.width, rect.height) / 2.5
        let radius = min(style.bite, limit)
        guard radius > 0.5 else { return nil }
        let out = diagonal(of: style.bigCut, in: rect)
        let corner = cornerPoint(style.bigCut, in: rect)
        // its centre sits just out past the corner, so the crescent goes well
        // past where the corner's own rounding would have cut
        let offset = radius * 0.18
        return (CGPoint(x: corner.x + out.x * offset, y: corner.y + out.y * offset), radius)
    }

    static func cornerPoint(_ corner: SheetShape.Corners, in rect: CGRect) -> CGPoint {
        if corner.contains(.topLeading) { return CGPoint(x: rect.minX, y: rect.maxY) }
        if corner.contains(.topTrailing) { return CGPoint(x: rect.maxX, y: rect.maxY) }
        if corner.contains(.bottomLeading) { return CGPoint(x: rect.minX, y: rect.minY) }
        return CGPoint(x: rect.maxX, y: rect.minY)
    }

    /// The unit vector from the centre out through `corner`.
    static func diagonal(of corner: SheetShape.Corners, in rect: CGRect) -> CGPoint {
        let p = cornerPoint(corner, in: rect)
        let dx = p.x - rect.midX, dy = p.y - rect.midY
        let length = max(0.0001, hypot(dx, dy))
        return CGPoint(x: dx / length, y: dy / length)
    }

    /// The outline with the moon across it.
    private static func shaded(in rect: CGRect, style: PanelStyle) -> CGPath {
        var clear = style
        clear.shade = 0
        let outline = path(in: rect, style: clear)
        guard let moon = moon(in: rect, style: style) else { return outline }
        if style.shade >= 0.999 { return CGMutablePath() }
        let disc = CGPath(ellipseIn: CGRect(x: moon.centre.x - moon.radius, y: moon.centre.y - moon.radius,
                                            width: moon.radius * 2, height: moon.radius * 2), transform: nil)
        return outline.subtracting(disc)
    }

    private static func solidPath(in rect: CGRect, style: PanelStyle) -> CGPath {
        if style.bite > 0 {
            var whole = style
            whole.bite = 0
            let outline = solidPath(in: rect, style: whole)
            guard let moon = biteMoon(in: rect, style: style) else { return outline }
            let disc = CGPath(ellipseIn: CGRect(x: moon.centre.x - moon.radius, y: moon.centre.y - moon.radius,
                                                width: moon.radius * 2, height: moon.radius * 2), transform: nil)
            return outline.subtracting(disc)
        }
        if style.ripple > 0 { return ripplePath(in: rect, style: style) }
        if style.step > 0 || style.molten > 0 { return forgePath(in: rect, style: style) }
        if style.facet > 0 { return facetPath(in: rect, style: style) }
        if style.bulge > 0 { return bulgePath(in: rect, style: style) }
        if style.petal > 0 { return petalPath(in: rect, style: style) }
        if style.bolt > 0 { return boltPath(in: rect, style: style) }
        if style.fracture > 0 { return fracturePath(in: rect, style: style) }
        if style.fold > 0 { return foldPath(in: rect, style: style) }
        if style.spike > 0 { return spikePath(in: rect, style: style) }
        if style.limb > 0 { return limbPath(in: rect, style: style) }
        if style.flare > 0, style.attachment == .none { return flarePath(in: rect, style: style) }
        if style.hud > 0 { return hudPath(in: rect, style: style) }
        if style.cut > 0 { return cutPath(in: rect, style: style) }
        if style.notch > 0 { return notchPath(in: rect, style: style) }
        let radius = max(0, min(style.radius, min(rect.width, rect.height) / 2))
        let fillet = max(0, min(style.filletRadius, min(rect.width, rect.height) / 2))
        let convex = style.convexCorners

        let topLeading = convex.contains(.topLeading) ? radius : 0
        let topTrailing = convex.contains(.topTrailing) ? radius : 0
        let bottomLeading = convex.contains(.bottomLeading) ? radius : 0
        let bottomTrailing = convex.contains(.bottomTrailing) ? radius : 0

        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + bottomLeading))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - topLeading))
        path.addArc(
            tangent1End: CGPoint(x: rect.minX, y: rect.maxY),
            tangent2End: CGPoint(x: rect.minX + topLeading, y: rect.maxY),
            radius: topLeading
        )
        path.addLine(to: CGPoint(x: rect.maxX - topTrailing, y: rect.maxY))
        path.addArc(
            tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
            tangent2End: CGPoint(x: rect.maxX, y: rect.maxY - topTrailing),
            radius: topTrailing
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + bottomTrailing))
        path.addArc(
            tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
            tangent2End: CGPoint(x: rect.maxX - bottomTrailing, y: rect.minY),
            radius: bottomTrailing
        )
        path.addLine(to: CGPoint(x: rect.minX + bottomLeading, y: rect.minY))
        path.addArc(
            tangent1End: CGPoint(x: rect.minX, y: rect.minY),
            tangent2End: CGPoint(x: rect.minX, y: rect.minY + bottomLeading),
            radius: bottomLeading
        )
        path.closeSubpath()

        guard fillet > 0 else { return path }
        for corner in corners(of: style.filletCorners) {
            path.addPath(filletPath(corner, in: rect, radius: fillet, attachment: style.attachment))
        }
        return path
    }

    private enum Corner {
        case topLeading, topTrailing, bottomLeading, bottomTrailing
    }

    /// The Arcane outline: each free corner scooped out with a concave arc,
    /// attached ones meeting the frame in the usual curved fillets.
    private static func notchPath(in rect: CGRect, style: PanelStyle) -> CGPath {
        let limit = min(rect.width, rect.height) / 2
        let convex = style.convexCorners
        func size(_ corner: SheetShape.Corners) -> CGFloat {
            convex.contains(corner) ? max(0, min(style.notch, limit)) : 0
        }
        let tl = size(.topLeading), tr = size(.topTrailing)
        let bl = size(.bottomLeading), br = size(.bottomTrailing)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + bl))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - tl))
        // each scoop is a quarter circle centred on the corner itself, so it
        // bites into the panel
        if tl > 0 {
            path.addArc(center: CGPoint(x: rect.minX, y: rect.maxY), radius: tl,
                        startAngle: -.pi / 2, endAngle: 0, clockwise: false)
        }
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.maxY))
        if tr > 0 {
            path.addArc(center: CGPoint(x: rect.maxX, y: rect.maxY), radius: tr,
                        startAngle: .pi, endAngle: .pi * 1.5, clockwise: false)
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + br))
        if br > 0 {
            path.addArc(center: CGPoint(x: rect.maxX, y: rect.minY), radius: br,
                        startAngle: .pi / 2, endAngle: .pi, clockwise: false)
        }
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.minY))
        if bl > 0 {
            path.addArc(center: CGPoint(x: rect.minX, y: rect.minY), radius: bl,
                        startAngle: 0, endAngle: .pi / 2, clockwise: false)
        }
        path.closeSubpath()

        let fillet = max(0, min(style.filletRadius, limit))
        guard fillet > 0 else { return path }
        for corner in corners(of: style.filletCorners) {
            path.addPath(filletPath(corner, in: rect, radius: fillet, attachment: style.attachment))
        }
        return path
    }

    /// The Neon outline: free corners cut off straight (one big, one small),
    /// attached ones meeting the frame in straight 45° flanges.
    private static func cutPath(in rect: CGRect, style: PanelStyle) -> CGPath {
        let limit = min(rect.width, rect.height) / 2
        let convex = style.convexCorners
        func cut(_ corner: SheetShape.Corners) -> CGFloat {
            guard convex.contains(corner) else { return 0 }
            let size = style.bigCut.contains(corner) ? style.cut : style.cut * 0.4
            return max(0, min(size, limit))
        }
        let tl = cut(.topLeading), tr = cut(.topTrailing)
        let bl = cut(.bottomLeading), br = cut(.bottomTrailing)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + bl))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - tl))
        path.addLine(to: CGPoint(x: rect.minX + tl, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - tr))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + br))
        path.addLine(to: CGPoint(x: rect.maxX - br, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.minY))
        path.closeSubpath()

        addFlanges(to: path, in: rect, style: style)
        return path
    }

    /// The Abyss outline, drawn as if the panel sat on the bottom edge: rounded
    /// free corners, and the far edge between them rolling in a wave — never
    /// past the rectangle, only dipping into it — then turned to the side it
    /// really sits on. Attached corners meet the frame in curved fillets.
    private static func ripplePath(in rect: CGRect, style: PanelStyle) -> CGPath {
        let vertical = style.attachment == .leading || style.attachment == .trailing
        let w = vertical ? rect.height : rect.width     // along the frame
        let h = vertical ? rect.width : rect.height     // out from it
        guard w > 0, h > 0 else { return CGMutablePath() }
        let r = max(0, min(style.radius, min(w, h) / 2))
        let depth = min(style.ripple, h / 4)
        let floating = style.attachment == .none
        // about three crests across a panel, however wide
        let wavelength = max(60, (w - 2 * r) / 3)

        func place(_ p: CGPoint) -> CGPoint {
            switch style.attachment {
            case .none, .bottom: return CGPoint(x: rect.minX + p.x, y: rect.minY + p.y)
            case .top: return CGPoint(x: rect.minX + p.x, y: rect.maxY - p.y)
            case .leading: return CGPoint(x: rect.minX + p.y, y: rect.minY + p.x)
            case .trailing: return CGPoint(x: rect.maxX - p.y, y: rect.minY + p.x)
            }
        }
        // corner arcs as polylines, so the whole outline maps through `place`
        func arc(centre: CGPoint, from a0: CGFloat, to a1: CGFloat) -> [CGPoint] {
            let steps = 8
            return (0...steps).map { i in
                let a = a0 + (a1 - a0) * CGFloat(i) / CGFloat(steps)
                return CGPoint(x: centre.x + r * cos(a), y: centre.y + r * sin(a))
            }
        }
        var points: [CGPoint] = []
        if floating && r > 0 {
            points += arc(centre: CGPoint(x: r, y: r), from: .pi * 1.5, to: .pi)
        } else {
            points.append(CGPoint(x: 0, y: 0))
        }
        points += r > 0 ? arc(centre: CGPoint(x: r, y: h - r), from: .pi, to: .pi / 2) : [CGPoint(x: 0, y: h)]
        // the wave: full height at the corners, easing in so it meets them flat
        let span = max(0, w - 2 * r)
        let steps = max(8, Int(span / 6))
        for i in 0...steps {
            let x = r + span * CGFloat(i) / CGFloat(steps)
            let u = span > 0 ? (x - r) / span : 0
            let envelope = sin(.pi * u)
            let wave = 0.5 - 0.5 * cos(2 * .pi * (x - r) / wavelength + style.ripplePhase)
            points.append(CGPoint(x: x, y: h - depth * envelope * wave))
        }
        points += r > 0 ? arc(centre: CGPoint(x: w - r, y: h - r), from: .pi / 2, to: 0) : [CGPoint(x: w, y: h)]
        if floating && r > 0 {
            points += arc(centre: CGPoint(x: w - r, y: r), from: 0, to: -.pi / 2)
        } else {
            points.append(CGPoint(x: w, y: 0))
        }
        let path = CGMutablePath()
        path.addLines(between: points.map(place))
        path.closeSubpath()

        let fillet = max(0, min(style.filletRadius, min(rect.width, rect.height) / 2))
        guard fillet > 0 else { return path }
        for corner in corners(of: style.filletCorners) {
            path.addPath(filletPath(corner, in: rect, radius: fillet, attachment: style.attachment))
        }
        return path
    }

    // MARK: the newer flagships

    /// An outline drawn as if the panel sat on the bottom edge — `x` along the
    /// frame, `y` out from it, `w`×`h` — then turned to the side it really
    /// sits on, with curved fillets where it meets the frame (or straight
    /// flanges, `flanges`). `profile` gives the outline's points in that
    /// space, starting at the near edge's leading end.
    private static func oriented(
        in rect: CGRect,
        style: PanelStyle,
        flanges: Bool = false,
        profile: (_ w: CGFloat, _ h: CGFloat, _ floating: Bool) -> [CGPoint]
    ) -> CGPath {
        let vertical = style.attachment == .leading || style.attachment == .trailing
        let w = vertical ? rect.height : rect.width
        let h = vertical ? rect.width : rect.height
        guard w > 0, h > 0 else { return CGMutablePath() }
        func place(_ p: CGPoint) -> CGPoint { orient(p, in: rect, attachment: style.attachment) }
        let path = CGMutablePath()
        path.addLines(between: profile(w, h, style.attachment == .none).map(place))
        path.closeSubpath()
        if flanges {
            addFlanges(to: path, in: rect, style: style)
        } else {
            let fillet = max(0, min(style.filletRadius, min(rect.width, rect.height) / 2))
            if fillet > 0 {
                for corner in corners(of: style.filletCorners) {
                    path.addPath(filletPath(corner, in: rect, radius: fillet, attachment: style.attachment))
                }
            }
        }
        return path
    }

    /// A point drawn as if the panel sat on the bottom edge (`oriented`'s
    /// space: x along the frame, y away from it), turned to the side it
    /// really sits on.
    private static func orient(_ p: CGPoint, in rect: CGRect, attachment: PanelAttachment) -> CGPoint {
        switch attachment {
        case .none, .bottom: return CGPoint(x: rect.minX + p.x, y: rect.minY + p.y)
        case .top: return CGPoint(x: rect.minX + p.x, y: rect.maxY - p.y)
        case .leading: return CGPoint(x: rect.minX + p.y, y: rect.minY + p.x)
        case .trailing: return CGPoint(x: rect.maxX - p.y, y: rect.minY + p.x)
        }
    }

    /// A quarter circle as points, from angle `a0` to `a1`.
    private static func arcPoints(_ centre: CGPoint, _ r: CGFloat, from a0: CGFloat, to a1: CGFloat,
                                  steps: Int = 8) -> [CGPoint] {
        (0...steps).map { i in
            let a = a0 + (a1 - a0) * CGFloat(i) / CGFloat(steps)
            return CGPoint(x: centre.x + r * cos(a), y: centre.y + r * sin(a))
        }
    }

    /// The Forge outline: each free corner cut in a two-step notch, like a
    /// machined plate, with straight flanges where it meets the frame. Melting,
    /// the far edge slumps into the panel in uneven lobes.
    private static func forgePath(in rect: CGRect, style: PanelStyle) -> CGPath {
        oriented(in: rect, style: style, flanges: true) { w, h, floating in
            let s = max(0, min(style.step, min(w, h) / 4))
            let half = s / 2
            var points: [CGPoint] = []
            // the near edge's corners: stepped too, when the panel floats
            if floating && s > 0 {
                points += [CGPoint(x: s, y: 0), CGPoint(x: s, y: half), CGPoint(x: half, y: half),
                           CGPoint(x: half, y: s), CGPoint(x: 0, y: s)]
            } else {
                points.append(CGPoint(x: 0, y: 0))
            }
            points += [CGPoint(x: 0, y: h - s), CGPoint(x: half, y: h - s), CGPoint(x: half, y: h - half),
                       CGPoint(x: s, y: h - half), CGPoint(x: s, y: h)]
            // the far edge: straight, or slumping where it runs molten
            let depth = min(style.molten, h * 0.45)
            if depth > 0.01 {
                let span = max(0, w - 2 * s)
                let count = max(8, Int(span / 5))
                for i in 1..<count {
                    let x = s + span * CGFloat(i) / CGFloat(count)
                    let u = (x - s) / max(1, span)
                    let a = style.moltenPhase
                    // three lobes of different reach, churning at different rates
                    var sag = 0.55 + 0.25 * sin(2 * .pi * u * 1.7 + a)
                    sag += 0.2 * sin(2 * .pi * u * 4.3 - a * 1.6)
                    sag += 0.12 * sin(2 * .pi * u * 9.1 + a * 2.3)
                    let envelope = pow(sin(.pi * u), 0.6)
                    points.append(CGPoint(x: x, y: h - depth * max(0, min(1, sag)) * envelope))
                }
            }
            points += [CGPoint(x: w - s, y: h), CGPoint(x: w - s, y: h - half), CGPoint(x: w - half, y: h - half),
                       CGPoint(x: w - half, y: h - s), CGPoint(x: w, y: h - s)]
            if floating && s > 0 {
                points += [CGPoint(x: w, y: s), CGPoint(x: w - half, y: s), CGPoint(x: w - half, y: half),
                           CGPoint(x: w - s, y: half), CGPoint(x: w - s, y: 0)]
            } else {
                points.append(CGPoint(x: w, y: 0))
            }
            return points
        }
    }

    /// The Frost outline: each free corner cut in two facets, the way a gem
    /// is, meeting the frame in curved fillets.
    private static func facetPath(in rect: CGRect, style: PanelStyle) -> CGPath {
        oriented(in: rect, style: style) { w, h, floating in
            let f = max(0, min(style.facet, min(w, h) / 3))
            // a corner as two facets: steep, then shallow
            func corner(_ origin: CGPoint, _ sx: CGFloat, _ sy: CGFloat) -> [CGPoint] {
                [CGPoint(x: origin.x, y: origin.y + sy * f),
                 CGPoint(x: origin.x + sx * f * 0.22, y: origin.y + sy * f * 0.42),
                 CGPoint(x: origin.x + sx * f * 0.42, y: origin.y + sy * f * 0.22),
                 CGPoint(x: origin.x + sx * f, y: origin.y)]
            }
            var points: [CGPoint] = []
            if floating {
                points += corner(CGPoint(x: 0, y: 0), 1, 1).reversed()
            } else {
                points.append(CGPoint(x: 0, y: 0))
            }
            points += corner(CGPoint(x: 0, y: h), 1, -1)
            points += corner(CGPoint(x: w, y: h), -1, -1).reversed()
            if floating {
                points += corner(CGPoint(x: w, y: 0), -1, 1)
            } else {
                points.append(CGPoint(x: w, y: 0))
            }
            return points
        }
    }

    /// Where the Frost panel's ice starts growing from, and cracks from.
    static func frostSeed(in rect: CGRect, style: PanelStyle) -> CGPoint {
        let corner = cornerPoint(style.bigCut, in: rect)
        // a little in from the corner, so the first crystals are inside
        return CGPoint(x: corner.x + (rect.midX - corner.x) * 0.12, y: corner.y + (rect.midY - corner.y) * 0.12)
    }

    /// The front of a Frost panel freezing over: a spiky star of ice grown
    /// out of the seed to `freeze` of the way across the panel.
    static func frostFront(in rect: CGRect, style: PanelStyle) -> CGPath {
        let seed = frostSeed(in: rect, style: style)
        let reach = hypot(rect.width, rect.height) * 1.05 * max(0, style.freeze)
        let path = CGMutablePath()
        let count = 54
        for i in 0..<count {
            let a = 2 * .pi * CGFloat(i) / CGFloat(count)
            // long and short spikes, unevenly, like dendrites
            let spike: CGFloat = i % 2 == 0 ? 1 : 0.8
            let wobble = 1 + 0.12 * sin(a * 5 + 1.3) + 0.07 * sin(a * 11 + 0.4)
            let r = reach * spike * wobble
            let p = CGPoint(x: seed.x + r * cos(a), y: seed.y + r * sin(a))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }

    /// The outline, kept only where the ice has reached.
    private static func frozen(in rect: CGRect, style: PanelStyle) -> CGPath {
        guard style.freeze > 0.002, rect.width > 0, rect.height > 0 else { return CGMutablePath() }
        var whole = style
        whole.freeze = 1
        return path(in: rect, style: whole).intersection(frostFront(in: rect, style: style))
    }

    /// The cracks a Frost panel shatters along: a few running out from the
    /// impact point, kinked, and a ring round it. In the rectangle's own
    /// coordinates.
    static func frostCracks(in rect: CGRect, style: PanelStyle) -> CGPath {
        let seed = CGPoint(x: rect.midX + rect.width * 0.12, y: rect.midY + rect.height * 0.08)
        let reach = hypot(rect.width, rect.height)
        let path = CGMutablePath()
        let rays = 7
        for i in 0..<rays {
            let a = 2 * .pi * CGFloat(i) / CGFloat(rays) + 0.35
            var p = seed
            path.move(to: p)
            var angle = a
            var travelled: CGFloat = 0
            var k = 0
            while travelled < reach {
                let leg = 28 + CGFloat((i * 37 + k * 23) % 40)
                // each leg turns a little, alternately
                angle += (k % 2 == 0 ? 0.28 : -0.22) * (i % 2 == 0 ? 1 : -1)
                p = CGPoint(x: p.x + leg * cos(angle), y: p.y + leg * sin(angle))
                path.addLine(to: p)
                travelled += leg
                k += 1
            }
        }
        let ring = min(rect.width, rect.height) * 0.22
        path.addEllipse(in: CGRect(x: seed.x - ring, y: seed.y - ring * 0.8, width: ring * 2, height: ring * 1.6))
        return path
    }

    /// The outline with its cracks opened into gaps `shatter` wide.
    private static func shattered(in rect: CGRect, style: PanelStyle) -> CGPath {
        guard style.shatter < 0.999, rect.width > 0, rect.height > 0 else { return CGMutablePath() }
        var whole = style
        whole.shatter = 0
        let outline = path(in: rect, style: whole)
        let gaps = frostCracks(in: rect, style: style)
            .copy(strokingWithWidth: 1 + 26 * style.shatter, lineCap: .round, lineJoin: .miter, miterLimit: 3)
        return outline.subtracting(gaps)
    }

    /// The Phosphor outline: a rounded screen whose edges bow outward toward
    /// their middles, the way a picture tube's glass does — inset at the
    /// corners, touching the rectangle at the middle of each free edge. The
    /// side against the frame stays straight, with curved fillets.
    private static func bulgePath(in rect: CGRect, style: PanelStyle) -> CGPath {
        oriented(in: rect, style: style) { w, h, floating in
            let b = max(0, min(style.bulge, min(w, h) / 8))
            let r = max(0, min(style.radius, min(w, h) / 2 - b))
            var points: [CGPoint] = []
            // an edge from a to b bowing outward (toward `out`) by `b` at its middle
            func edge(_ a: CGPoint, _ z: CGPoint, out: CGPoint) -> [CGPoint] {
                let steps = 16
                return (1..<steps).map { i in
                    let u = CGFloat(i) / CGFloat(steps)
                    let bow = b * sin(.pi * u)
                    return CGPoint(x: a.x + (z.x - a.x) * u + out.x * bow, y: a.y + (z.y - a.y) * u + out.y * bow)
                }
            }
            let lo: CGFloat = floating ? b : 0
            // the leading side, bottom to top
            if floating {
                points += arcPoints(CGPoint(x: b + r, y: b + r), r, from: .pi * 1.5, to: .pi)
            } else {
                points.append(CGPoint(x: 0, y: 0))
            }
            let sideX: CGFloat = floating ? b : 0
            points += edge(CGPoint(x: sideX, y: lo + (floating ? r : 0)), CGPoint(x: sideX, y: h - b - r),
                           out: CGPoint(x: floating ? -1 : 0, y: 0))
            points += arcPoints(CGPoint(x: sideX + r, y: h - b - r), r, from: .pi, to: .pi / 2)
            // the far edge
            points += edge(CGPoint(x: sideX + r, y: h - b), CGPoint(x: w - sideX - r, y: h - b), out: CGPoint(x: 0, y: 1))
            points += arcPoints(CGPoint(x: w - sideX - r, y: h - b - r), r, from: .pi / 2, to: 0)
            points += edge(CGPoint(x: w - sideX, y: h - b - r), CGPoint(x: w - sideX, y: lo + (floating ? r : 0)),
                           out: CGPoint(x: floating ? 1 : 0, y: 0))
            if floating {
                points += arcPoints(CGPoint(x: w - b - r, y: b + r), r, from: 0, to: -.pi / 2)
                points += edge(CGPoint(x: w - b - r, y: b), CGPoint(x: b + r, y: b), out: CGPoint(x: 0, y: -1))
            } else {
                points.append(CGPoint(x: w, y: 0))
            }
            return points
        }
    }

    /// The Sakura outline: generously rounded, with the cleft of a cherry
    /// petal's tip notched into the middle of the far edge.
    private static func petalPath(in rect: CGRect, style: PanelStyle) -> CGPath {
        oriented(in: rect, style: style) { w, h, floating in
            let r = max(0, min(style.radius * 1.25, min(w, h) / 2))
            let n = max(0, min(style.petal, h / 5, (w - 2 * r) / 4))
            var points: [CGPoint] = []
            if floating {
                points += arcPoints(CGPoint(x: r, y: r), r, from: .pi * 1.5, to: .pi)
            } else {
                points.append(CGPoint(x: 0, y: 0))
            }
            points += arcPoints(CGPoint(x: r, y: h - r), r, from: .pi, to: .pi / 2)
            // the far edge, dipping into the cleft at its middle: sharp at the
            // bottom, easing out to the edge either side
            let reach = n * 1.6
            let span = w - 2 * r
            let count = max(12, Int(span / 4))
            for i in 1..<count {
                let x = r + span * CGFloat(i) / CGFloat(count)
                let d = abs(x - w / 2)
                let dip = d < reach ? n * pow(1 - d / reach, 1.7) : 0
                points.append(CGPoint(x: x, y: h - dip))
            }
            points += arcPoints(CGPoint(x: w - r, y: h - r), r, from: .pi / 2, to: 0)
            if floating {
                points += arcPoints(CGPoint(x: w - r, y: r), r, from: 0, to: -.pi / 2)
            } else {
                points.append(CGPoint(x: w, y: 0))
            }
            return points
        }
    }

    /// The Tempest outline: corners clipped short, and a lightning bolt's
    /// zigzag fracture cut into the far edge toward its big corner, with
    /// straight flanges where it meets the frame.
    private static func boltPath(in rect: CGRect, style: PanelStyle) -> CGPath {
        // the fracture sits toward the big corner: in the drawing's own space
        // that is the start of the far edge for a floating or bottom panel,
        // and its end for the others (see `bigCut` and `oriented`)
        let mirrored = style.attachment != .none && style.attachment != .bottom
        return oriented(in: rect, style: style, flanges: true) { w, h, floating in
            let z = max(0, min(style.bolt, h / 5))
            let c = max(0, min(z * 0.8, min(w, h) / 4))
            var points: [CGPoint] = []
            if floating {
                points += [CGPoint(x: c, y: 0), CGPoint(x: 0, y: c)]
            } else {
                points.append(CGPoint(x: 0, y: 0))
            }
            points += [CGPoint(x: 0, y: h - c), CGPoint(x: c, y: h)]
            // the bolt: down, back, further down, back up — a jagged dent
            let start = (mirrored ? 0.58 : 0.16) * w
            let unit = max(6, min(w * 0.05, 22))
            let zig: [(CGFloat, CGFloat)] = [(0, 0), (1.1, 0.55), (0.9, 0.3), (2.1, 1.0), (1.9, 0.62), (3.0, 0.82), (4.0, 0)]
            for (dx, dy) in zig {
                points.append(CGPoint(x: start + dx * unit, y: h - dy * z))
            }
            points += [CGPoint(x: w - c, y: h), CGPoint(x: w, y: h - c)]
            if floating {
                points += [CGPoint(x: w, y: c), CGPoint(x: w - c, y: 0)]
            } else {
                points.append(CGPoint(x: w, y: 0))
            }
            return points
        }
    }

    /// The Obsidian outline: every free corner knapped away in a conchoidal
    /// scoop — a curve sunk into the glass between two sharp ridges — the big
    /// corner's deepest, with two shallower flake scars running on from it
    /// along the far edge. Straight flanges where it meets the frame.
    private static func fracturePath(in rect: CGRect, style: PanelStyle) -> CGPath {
        // the big corner is the far edge's start for a floating or bottom
        // panel, and its end for the others (see `boltPath`)
        let mirrored = style.attachment != .none && style.attachment != .bottom
        return oriented(in: rect, style: style, flanges: true) { w, h, floating in
            let f = max(0, min(style.fracture, min(w, h) / 4))
            let big = f * 1.35, small = f * 0.8, near = f * 0.55
            // a scoop from `a` to `b`, sunk into the panel (on the right of
            // the way the outline runs), sharp where it meets the edge
            func scoop(_ a: CGPoint, _ b: CGPoint, _ depth: CGFloat, steps: Int = 10) -> [CGPoint] {
                let dx = b.x - a.x, dy = b.y - a.y
                let length = max(0.001, hypot(dx, dy))
                let inward = CGPoint(x: dy / length, y: -dx / length)
                return (1...steps).map { i in
                    let t = CGFloat(i) / CGFloat(steps)
                    // a shell's curve: deepest a little past the middle
                    let sink = depth * sin(.pi * pow(t, 1.25))
                    return CGPoint(x: a.x + dx * t + inward.x * sink, y: a.y + dy * t + inward.y * sink)
                }
            }
            var points: [CGPoint] = []
            if floating && near > 0 {
                points.append(CGPoint(x: near, y: 0))
                points += scoop(CGPoint(x: near, y: 0), CGPoint(x: 0, y: near), near * 0.3, steps: 6)
            } else {
                points.append(CGPoint(x: 0, y: 0))
            }
            let left = mirrored ? small : big, right = mirrored ? big : small
            points.append(CGPoint(x: 0, y: h - left))
            points += scoop(CGPoint(x: 0, y: h - left), CGPoint(x: left, y: h), left * 0.36)
            // the flake scars beside the big corner, smaller as they go
            let span = w - left - right
            let scars: [(length: CGFloat, depth: CGFloat)] = [(f * 2.6, f * 0.3), (f * 1.6, f * 0.14)]
            let room = scars.reduce(0) { $0 + $1.length }
            if f > 0, span > room * 1.6 {
                var x = mirrored ? w - right - room : left
                for scar in (mirrored ? scars.reversed() : scars) {
                    points += scoop(CGPoint(x: x, y: h), CGPoint(x: x + scar.length, y: h), scar.depth, steps: 8)
                    x += scar.length
                }
            }
            points.append(CGPoint(x: w - right, y: h))
            points += scoop(CGPoint(x: w - right, y: h), CGPoint(x: w, y: h - right), right * 0.36)
            if floating && near > 0 {
                points.append(CGPoint(x: w, y: near))
                points += scoop(CGPoint(x: w, y: near), CGPoint(x: w - near, y: 0), near * 0.3, steps: 6)
            } else {
                points.append(CGPoint(x: w, y: 0))
            }
            return points
        }
    }

    /// How big the Solitude fold is on a panel this size: never more than a
    /// third of its short side, so a panel still opening keeps its shape.
    private static func foldSize(_ style: PanelStyle, w: CGFloat, h: CGFloat) -> CGFloat {
        max(0, min(style.fold, min(w, h) / 3))
    }

    /// The Solitude outline: square, the big corner folded back in one
    /// 45-degree bevel, straight flanges where it meets the frame.
    private static func foldPath(in rect: CGRect, style: PanelStyle) -> CGPath {
        // the big corner is the far edge's start for a floating or bottom
        // panel, and its end for the others (see `boltPath`)
        let mirrored = style.attachment != .none && style.attachment != .bottom
        return oriented(in: rect, style: style, flanges: true) { w, h, _ in
            let f = foldSize(style, w: w, h: h)
            if mirrored {
                return [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: h), CGPoint(x: w - f, y: h),
                        CGPoint(x: w, y: h - f), CGPoint(x: w, y: 0)]
            }
            return [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: h - f), CGPoint(x: f, y: h),
                    CGPoint(x: w, y: h), CGPoint(x: w, y: 0)]
        }
    }

    /// The Solitude fold's bevel, as a line from the side edge to the far
    /// edge; nil without one.
    static func foldEdge(in rect: CGRect, style: PanelStyle) -> (from: CGPoint, to: CGPoint)? {
        guard style.fold > 0 else { return nil }
        let vertical = style.attachment == .leading || style.attachment == .trailing
        let w = vertical ? rect.height : rect.width
        let h = vertical ? rect.width : rect.height
        guard w > 0, h > 0 else { return nil }
        let f = foldSize(style, w: w, h: h)
        let mirrored = style.attachment != .none && style.attachment != .bottom
        let a = mirrored ? CGPoint(x: w, y: h - f) : CGPoint(x: 0, y: h - f)
        let b = mirrored ? CGPoint(x: w - f, y: h) : CGPoint(x: f, y: h)
        return (orient(a, in: rect, attachment: style.attachment), orient(b, in: rect, attachment: style.attachment))
    }

    /// The Dusk portal: how far the disc it opens through reaches, for a
    /// panel this size — at 1, past every corner.
    public static func irisRadius(in rect: CGRect, iris: CGFloat) -> CGFloat {
        hypot(rect.width, rect.height) / 2 * 1.02 * max(0, iris)
    }

    /// The outline, only where the Dusk portal has opened.
    private static func irised(in rect: CGRect, style: PanelStyle) -> CGPath {
        let r = irisRadius(in: rect, iris: style.iris)
        guard r > 0.5 else { return CGMutablePath() }
        let disc = CGPath(ellipseIn: CGRect(x: rect.midX - r, y: rect.midY - r, width: r * 2, height: r * 2),
                          transform: nil)
        // Still inside the outline (it reaches at least half the short side
        // less its curves): the disc is the shape, no boolean work needed —
        // which this is asked for every frame of the opening.
        let inscribed = min(rect.width, rect.height) / 2 - max(style.limb, style.radius * 0.3) - 1
        if r <= inscribed { return disc }
        var whole = style
        whole.iris = 1
        return path(in: rect, style: whole).intersection(disc)
    }

    // MARK: Astral

    /// The star an Astral panel opens as, `amount` (0…1) of the way: a thin
    /// four-point sparkle at first, stretched to the panel's proportions; its
    /// points reach the edges at two thirds, and by 1 it has swollen past
    /// every corner.
    public static func sparklePath(in rect: CGRect, amount: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let u = max(0, min(1, amount))
        guard u > 0.001, rect.width > 0, rect.height > 0 else { return path }
        // a superellipse: under 1 its sides are hollow, at 2 it's an ellipse
        let power = 0.4 + 1.6 * pow(u, 3)
        let a = rect.width / 2 * 1.5 * u, b = rect.height / 2 * 1.5 * u
        let count = 96
        let points = (0..<count).map { i -> CGPoint in
            let angle = CGFloat(i) / CGFloat(count) * 2 * .pi
            let c = cos(angle), s = sin(angle)
            return CGPoint(x: rect.midX + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / power),
                           y: rect.midY + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / power))
        }
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// The outline, only where the star has reached.
    private static func sparkled(in rect: CGRect, style: PanelStyle) -> CGPath {
        let star = sparklePath(in: rect, amount: style.sparkle)
        guard !star.isEmpty else { return star }
        var whole = style
        whole.sparkle = 1
        return path(in: rect, style: whole).intersection(star)
    }

    /// The flare's measures on a panel this size: how far in the edges sit,
    /// and how far from a corner they start out for it (across, and up).
    private static func flareSize(_ style: PanelStyle, _ size: CGSize) -> (inset: CGFloat, across: CGFloat, up: CGFloat) {
        let across = min(110, size.width * 0.32), up = min(110, size.height * 0.4)
        return (max(0, min(style.flare, min(across, up) / 4)), across, up)
    }

    /// One edge's half, from its corner to where it runs straight: how far
    /// along it, and how far in.
    private static func flareSweep(inset: CGFloat, length: CGFloat) -> [CGPoint] {
        (0...14).map { i in
            let t = pow(CGFloat(i) / 14, 1.4)
            return CGPoint(x: length * t, y: inset * (1 - pow(1 - t, 3)))
        }
    }

    /// The Astral outline: four edges, each sweeping out to a sharp tip at
    /// both its corners.
    private static func flarePath(in rect: CGRect, style: PanelStyle) -> CGPath {
        let (inset, across, up) = flareSize(style, rect.size)
        let h = flareSweep(inset: inset, length: across), v = flareSweep(inset: inset, length: up)
        var points: [CGPoint] = []
        points += h.map { CGPoint(x: rect.minX + $0.x, y: rect.maxY - $0.y) }
        points += h.reversed().map { CGPoint(x: rect.maxX - $0.x, y: rect.maxY - $0.y) }
        points += v.dropFirst().map { CGPoint(x: rect.maxX - $0.y, y: rect.maxY - $0.x) }
        points += v.reversed().map { CGPoint(x: rect.maxX - $0.y, y: rect.minY + $0.x) }
        points += h.dropFirst().map { CGPoint(x: rect.maxX - $0.x, y: rect.minY + $0.y) }
        points += h.reversed().map { CGPoint(x: rect.minX + $0.x, y: rect.minY + $0.y) }
        points += v.dropFirst().map { CGPoint(x: rect.minX + $0.y, y: rect.minY + $0.x) }
        points += v.reversed().dropLast().map { CGPoint(x: rect.minX + $0.y, y: rect.maxY - $0.x) }
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// The outline in eight runs, each from the middle of an edge to one of
    /// its corners: the way light goes round an Astral panel. Any panel's
    /// (a window's border has them too): without a flare they're straight.
    public static func flareRuns(in rect: CGRect, style: PanelStyle) -> [CGPath] {
        let (inset, across, up) = flareSize(style, rect.size)
        let h = Array(flareSweep(inset: inset, length: across).reversed())
        let v = Array(flareSweep(inset: inset, length: up).reversed())
        func run(_ points: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points)
            return path
        }
        let top = rect.maxY, foot = rect.minY, left = rect.minX, right = rect.maxX
        return [
            run([CGPoint(x: rect.midX, y: top - inset)] + h.map { CGPoint(x: left + $0.x, y: top - $0.y) }),
            run([CGPoint(x: rect.midX, y: top - inset)] + h.map { CGPoint(x: right - $0.x, y: top - $0.y) }),
            run([CGPoint(x: rect.midX, y: foot + inset)] + h.map { CGPoint(x: left + $0.x, y: foot + $0.y) }),
            run([CGPoint(x: rect.midX, y: foot + inset)] + h.map { CGPoint(x: right - $0.x, y: foot + $0.y) }),
            run([CGPoint(x: left + inset, y: rect.midY)] + v.map { CGPoint(x: left + $0.y, y: top - $0.x) }),
            run([CGPoint(x: left + inset, y: rect.midY)] + v.map { CGPoint(x: left + $0.y, y: foot + $0.x) }),
            run([CGPoint(x: right - inset, y: rect.midY)] + v.map { CGPoint(x: right - $0.y, y: top - $0.x) }),
            run([CGPoint(x: right - inset, y: rect.midY)] + v.map { CGPoint(x: right - $0.y, y: foot + $0.x) }),
        ]
    }

    /// How far each of the Dusk bar's starred ends reaches in from its tip:
    /// the star and the neck that narrows into it.
    public static func spikeLength(_ style: PanelStyle, width: CGFloat = .infinity) -> CGFloat {
        spikeRadius(style, width: width) * 2.9
    }

    private static func spikeRadius(_ style: PanelStyle, width: CGFloat) -> CGFloat {
        max(0, min(style.spike, width / 8))
    }

    /// The centres of the Dusk bar's two end stars (leading, trailing).
    public static func spikeStars(in rect: CGRect, style: PanelStyle) -> (CGPoint, CGPoint)? {
        let s = spikeRadius(style, width: rect.width)
        guard s > 0 else { return nil }
        return (CGPoint(x: rect.minX + s, y: rect.midY), CGPoint(x: rect.maxX - s, y: rect.midY))
    }

    /// The Dusk bar: a long body whose ends each narrow to a neck and finish
    /// in a four-point star — its top and bottom points reaching back out to
    /// the body's edges, its outer point the bar's tip.
    private static func spikePath(in rect: CGRect, style: PanelStyle) -> CGPath {
        let s = spikeRadius(style, width: rect.width)
        let h = rect.height / 2
        let neck = max(1.5, h * 0.2)
        let length = s * 2.9
        // One end's top edge, from where the body ends to the tip, as
        // (distance in from the tip, height above the middle).
        func cubic(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p3: CGPoint, steps: Int) -> [CGPoint] {
            (1...steps).map { i in
                let t = CGFloat(i) / CGFloat(steps), m = 1 - t
                return CGPoint(x: m * m * m * p0.x + 3 * m * m * t * c1.x + 3 * m * t * t * c2.x + t * t * t * p3.x,
                               y: m * m * m * p0.y + 3 * m * m * t * c1.y + 3 * m * t * t * c2.y + t * t * t * p3.y)
            }
        }
        func quad(_ p0: CGPoint, _ c: CGPoint, _ p2: CGPoint, steps: Int) -> [CGPoint] {
            (1...steps).map { i in
                let t = CGFloat(i) / CGFloat(steps), m = 1 - t
                return CGPoint(x: m * m * p0.x + 2 * m * t * c.x + t * t * p2.x, y: m * m * p0.y + 2 * m * t * c.y + t * t * p2.y)
            }
        }
        let start = CGPoint(x: length, y: h)
        let throat = CGPoint(x: 2 * s, y: neck)
        let crown = CGPoint(x: s, y: h)
        var top = [start]
        top += cubic(start, CGPoint(x: length - (length - 2 * s) * 0.5, y: h),
                     CGPoint(x: 2 * s + (length - 2 * s) * 0.45, y: neck), throat, steps: 10)
        top += quad(throat, CGPoint(x: s * 1.22, y: h * 0.22), crown, steps: 10)
        top += quad(crown, CGPoint(x: s * 0.78, y: h * 0.22), .zero, steps: 10)
        // the bottom edge mirrors it, from the tip back to the body
        let bottom = top.reversed().map { CGPoint(x: $0.x, y: -$0.y) }

        let path = CGMutablePath()
        let my = rect.midY
        // the trailing end: top in to the tip, then the bottom back out
        path.move(to: CGPoint(x: rect.minX + length, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - length, y: rect.maxY))
        for p in top.dropFirst() + bottom.dropFirst() { path.addLine(to: CGPoint(x: rect.maxX - p.x, y: my + p.y)) }
        // along the foot, then the leading end the same way, mirrored
        path.addLine(to: CGPoint(x: rect.minX + length, y: rect.minY))
        // (the bottom from the body in to the tip, then the top back out)
        for p in top.map({ CGPoint(x: $0.x, y: -$0.y) }).dropFirst() + top.reversed().dropFirst() {
            path.addLine(to: CGPoint(x: rect.minX + p.x, y: my + p.y))
        }
        path.closeSubpath()
        return path
    }

    /// How far the Dusk limb bows on a panel this size: never more than a
    /// sixth of its depth or a fortieth of its length.
    static func limbSize(_ style: PanelStyle, w: CGFloat, h: CGFloat) -> CGFloat {
        max(0, min(style.limb, h / 6, w / 40))
    }

    /// The Dusk outline: generously rounded, its far edge bowed outward in
    /// one long curve, the horizon of a planet seen from orbit.
    private static func limbPath(in rect: CGRect, style: PanelStyle) -> CGPath {
        oriented(in: rect, style: style) { w, h, floating in
            let bow = limbSize(style, w: w, h: h)
            let r = max(0, min(style.radius * 1.15, min(w, h - bow) / 2))
            var points: [CGPoint] = []
            if floating {
                points += arcPoints(CGPoint(x: r, y: r), r, from: .pi * 1.5, to: .pi)
            } else {
                points.append(CGPoint(x: 0, y: 0))
            }
            // the corners sit `bow` below the crest
            let shoulder = h - bow
            points += arcPoints(CGPoint(x: r, y: shoulder - r), r, from: .pi, to: .pi / 2)
            let span = w - 2 * r
            let count = max(16, Int(span / 6))
            for i in 1..<count {
                let u = CGFloat(i) / CGFloat(count) * 2 - 1   // -1…1 along the edge
                points.append(CGPoint(x: r + span * CGFloat(i) / CGFloat(count), y: shoulder + bow * (1 - u * u)))
            }
            points += arcPoints(CGPoint(x: w - r, y: shoulder - r), r, from: .pi / 2, to: 0)
            if floating {
                points += arcPoints(CGPoint(x: w - r, y: r), r, from: 0, to: -.pi / 2)
            } else {
                points.append(CGPoint(x: w, y: 0))
            }
            return points
        }
    }

    /// The Dusk limb's crest line — the far edge between its shoulders — as
    /// a path, for the atmosphere drawn along it; nil without a limb.
    static func limbEdge(in rect: CGRect, style: PanelStyle) -> CGPath? {
        guard style.limb > 0 else { return nil }
        let vertical = style.attachment == .leading || style.attachment == .trailing
        let w = vertical ? rect.height : rect.width
        let h = vertical ? rect.width : rect.height
        guard w > 0, h > 0 else { return nil }
        let bow = limbSize(style, w: w, h: h)
        let r = max(0, min(style.radius * 1.15, min(w, h - bow) / 2))
        let shoulder = h - bow
        var points = arcPoints(CGPoint(x: r, y: shoulder - r), r, from: .pi * 0.75, to: .pi / 2)
        let span = w - 2 * r
        let count = max(16, Int(span / 6))
        for i in 1..<count {
            let u = CGFloat(i) / CGFloat(count) * 2 - 1
            points.append(CGPoint(x: r + span * CGFloat(i) / CGFloat(count), y: shoulder + bow * (1 - u * u)))
        }
        points += arcPoints(CGPoint(x: w - r, y: shoulder - r), r, from: .pi / 2, to: .pi / 4)
        let path = CGMutablePath()
        path.addLines(between: points.map { orient($0, in: rect, attachment: style.attachment) })
        return path
    }

    /// The Stark outline, drawn as if the panel sat on the bottom edge — the
    /// far edge on top, its middle third raised as a tab — then turned to the
    /// side it really sits on.
    private static func hudPath(in rect: CGRect, style: PanelStyle) -> CGPath {
        let vertical = style.attachment == .leading || style.attachment == .trailing
        let w = vertical ? rect.height : rect.width     // along the frame
        let h = vertical ? rect.width : rect.height     // out from it
        let c = max(0, min(style.hud, min(w, h) / 3))
        // the tab stands this proud of the rest of the far edge
        let rise = min(5, h / 6)
        let tabL = w * 0.34, tabR = w * 0.66
        let floating = style.attachment == .none
        var points: [CGPoint] = []
        if floating {
            points += [CGPoint(x: c, y: 0), CGPoint(x: 0, y: c)]
        } else {
            points.append(CGPoint(x: 0, y: 0))
        }
        points += [
            CGPoint(x: 0, y: h - rise - c),
            CGPoint(x: c, y: h - rise),
            CGPoint(x: tabL - rise, y: h - rise),
            CGPoint(x: tabL, y: h),
            CGPoint(x: tabR, y: h),
            CGPoint(x: tabR + rise, y: h - rise),
            CGPoint(x: w - c, y: h - rise),
            CGPoint(x: w, y: h - rise - c),
        ]
        if floating {
            points += [CGPoint(x: w, y: c), CGPoint(x: w - c, y: 0)]
        } else {
            points.append(CGPoint(x: w, y: 0))
        }
        // (x along the frame, y away from it) → the real rectangle
        func place(_ p: CGPoint) -> CGPoint {
            switch style.attachment {
            case .none, .bottom: return CGPoint(x: rect.minX + p.x, y: rect.minY + p.y)
            case .top: return CGPoint(x: rect.minX + p.x, y: rect.maxY - p.y)
            case .leading: return CGPoint(x: rect.minX + p.y, y: rect.minY + p.x)
            case .trailing: return CGPoint(x: rect.maxX - p.y, y: rect.minY + p.x)
            }
        }
        let path = CGMutablePath()
        path.addLines(between: points.map(place))
        path.closeSubpath()
        addFlanges(to: path, in: rect, style: style)
        return path
    }

    /// Straight 45° flanges where the panel meets the frame: the fillets'
    /// wedges with their arcs pulled straight.
    private static func addFlanges(to path: CGMutablePath, in rect: CGRect, style: PanelStyle) {
        let flange = max(0, min(style.filletRadius, min(rect.width, rect.height) / 2))
        guard flange > 0 else { return }
        for corner in corners(of: style.filletCorners) {
            let wedge = filletPath(corner, in: rect, radius: flange, attachment: style.attachment)
            var points: [CGPoint] = []
            wedge.applyWithBlock { element in
                let e = element.pointee
                switch e.type {
                case .moveToPoint, .addLineToPoint: points.append(e.points[0])
                case .addQuadCurveToPoint: points.append(e.points[1])
                case .addCurveToPoint: points.append(e.points[2])
                default: break
                }
            }
            guard points.count >= 3 else { continue }
            let corner = points[0], outward = points[1], along = points[points.count - 1]
            path.move(to: corner)
            path.addLine(to: outward)
            path.addLine(to: along)
            path.closeSubpath()
        }
    }

    private static func corners(of set: SheetShape.Corners) -> [Corner] {
        var result: [Corner] = []
        if set.contains(.topLeading) { result.append(.topLeading) }
        if set.contains(.topTrailing) { result.append(.topTrailing) }
        if set.contains(.bottomLeading) { result.append(.bottomLeading) }
        if set.contains(.bottomTrailing) { result.append(.bottomTrailing) }
        return result
    }

    /// The wedge at one corner: out from the panel along the frame, and along the
    /// panel's edge to the other side of the corner, joined by a concave arc.
    private static func filletPath(
        _ corner: Corner,
        in rect: CGRect,
        radius: CGFloat,
        attachment: PanelAttachment
    ) -> CGPath {
        let path = CGMutablePath()
        let cornerPoint: CGPoint
        let outward: CGPoint
        let along: CGPoint
        switch (attachment, corner) {
        // hanging from the bar (or the frame's top): the fillets curve up
        // into the edge it hangs from
        case (.top, .topLeading):
            cornerPoint = CGPoint(x: rect.minX, y: rect.maxY)
            outward = CGPoint(x: rect.minX - radius, y: rect.maxY)
            along = CGPoint(x: rect.minX, y: rect.maxY - radius)
        case (.top, .topTrailing):
            cornerPoint = CGPoint(x: rect.maxX, y: rect.maxY)
            outward = CGPoint(x: rect.maxX + radius, y: rect.maxY)
            along = CGPoint(x: rect.maxX, y: rect.maxY - radius)
        case (.bottom, .bottomLeading):
            cornerPoint = CGPoint(x: rect.minX, y: rect.minY)
            outward = CGPoint(x: rect.minX - radius, y: rect.minY)
            along = CGPoint(x: rect.minX, y: rect.minY + radius)
        case (.bottom, .bottomTrailing):
            cornerPoint = CGPoint(x: rect.maxX, y: rect.minY)
            outward = CGPoint(x: rect.maxX + radius, y: rect.minY)
            along = CGPoint(x: rect.maxX, y: rect.minY + radius)
        case (.leading, .topLeading):
            cornerPoint = CGPoint(x: rect.minX, y: rect.maxY)
            outward = CGPoint(x: rect.minX, y: rect.maxY + radius)
            along = CGPoint(x: rect.minX + radius, y: rect.maxY)
        case (.leading, .bottomLeading):
            cornerPoint = CGPoint(x: rect.minX, y: rect.minY)
            outward = CGPoint(x: rect.minX, y: rect.minY - radius)
            along = CGPoint(x: rect.minX + radius, y: rect.minY)
        case (.trailing, .topTrailing):
            cornerPoint = CGPoint(x: rect.maxX, y: rect.maxY)
            outward = CGPoint(x: rect.maxX, y: rect.maxY + radius)
            along = CGPoint(x: rect.maxX - radius, y: rect.maxY)
        case (.trailing, .bottomTrailing):
            cornerPoint = CGPoint(x: rect.maxX, y: rect.minY)
            outward = CGPoint(x: rect.maxX, y: rect.minY - radius)
            along = CGPoint(x: rect.maxX - radius, y: rect.minY)
        default:
            return path
        }
        path.move(to: cornerPoint)
        path.addLine(to: outward)
        path.addArc(tangent1End: cornerPoint, tangent2End: along, radius: radius)
        path.closeSubpath()
        return path
    }
}

/// The panel outline as a SwiftUI shape, so a panel's content agrees with its
/// glass about where the edges and fillets are.
public struct PanelShape: Shape {
    public var style: PanelStyle

    public init(style: PanelStyle) {
        self.style = style
    }

    public func path(in rect: CGRect) -> Path {
        let path = PanelGeometry.path(in: rect, style: style)
        // AppKit's outline has y growing upward; SwiftUI's space has it growing
        // downward, so mirror it about the halfway line.
        let flip = CGAffineTransform(1, 0, 0, -1, 0, rect.height)
        return Path(path.copy(using: [flip]) ?? path)
    }
}

/// What the launchers need in order to take their glass from the frame.
public struct PanelSurfaceSettings: Equatable, Sendable {
    public var radius: CGFloat
    public var filletRadius: CGFloat

    public init(radius: CGFloat, filletRadius: CGFloat = 22) {
        self.radius = radius
        self.filletRadius = filletRadius
    }
}

/// A launcher panel's glass, as the surface holder needs to know it: where the
/// panel rests on screen, its outline, and how far it still is from resting.
public struct SurfacePanel: Equatable, Sendable {
    public var rect: NSRect
    public var style: PanelStyle
    public var offset: CGSize

    public init(rect: NSRect, style: PanelStyle, offset: CGSize) {
        self.rect = rect
        self.style = style
        self.offset = offset
    }
}

/// Draws a launcher panel's surface.
///
/// While the frame is on, the panel's glass lives on the frame's surface and
/// this only fills the panel's outline with the tint — the panel is masked to
/// the same outline, so the two agree about the edges and the fillets. With the
/// frame off, the panel draws its own material exactly as it used to.
struct PanelSurface: ViewModifier {
    @ObservedObject var viewModel: BarViewModel
    let edge: OverlayEdge
    let fallback: SheetShape
    /// The panel's window draws its glass (it hangs from the bar).
    @Environment(\.panelGlassProvided) private var provided

    func body(content: Content) -> some View {
        surface(content).stillWhenReduced()
    }

    @ViewBuilder
    private func surface(_ content: Content) -> some View {
        if provided || viewModel.panelStyle(for: edge) != nil {
            // The frame's surface provides both the glass and the tint; the
            // panel only contributes content. The panel's own window masks it to
            // the same outline, so the two agree about edges and fillets.
            content
        } else {
            content
                .background {
                    ZStack {
                        if viewModel.appearance.blur { VisualEffectBackground() }
                        viewModel.appearance.background.color
                    }
                }
                .clipShape(fallback)
        }
    }
}

/// The shell's slide curve, sampled so a per-frame driver can use the same
/// shape as Core Animation would: strongly decelerating on the way out, crisp on
/// the way back in.
public enum SlideEasing {
    /// A cubic-bezier step for the panels' stepped geometry.
    ///
    /// Both directions stay within 0…1: a panel arrives quickly and stops at its
    /// resting size, with no bounce past it. The springiness lives in the rows
    /// and selections inside the panel instead.
    public static func value(_ t: CGFloat, opening: Bool) -> CGFloat {
        let c1x: CGFloat = opening ? 0.18 : 0.42
        let c1y: CGFloat = opening ? 1.00 : 0.00
        let c2x: CGFloat = opening ? 0.36 : 1.00
        let c2y: CGFloat = opening ? 1.00 : 1.00
        if t <= 0 { return 0 }
        if t >= 1 { return 1 }
        func bezier(_ p1: CGFloat, _ p2: CGFloat, _ x: CGFloat) -> CGFloat {
            let mt = 1 - x
            return 3 * mt * mt * x * p1 + 3 * mt * x * x * p2 + x * x * x
        }
        var low: CGFloat = 0
        var high: CGFloat = 1
        for _ in 0..<24 {
            let mid = (low + high) / 2
            if bezier(c1x, c2x, mid) < t { low = mid } else { high = mid }
        }
        return bezier(c1y, c2y, (low + high) / 2)
    }
}
