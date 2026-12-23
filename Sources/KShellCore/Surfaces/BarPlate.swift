import AppKit
import SwiftUI

/// The bar cut as one of the theme's panels (`[bar] shape = "panel"`): a plate
/// set in from the frame's sides, its corners the theme's — Arcane's scooped,
/// Neon's cut — hanging from the frame on curved fillets, or floating a little
/// clear of it for a theme whose menus float.
///
/// The bar's window keeps its full width: the plate is the shape its glass, its
/// tint and its mask are cut to, and the widgets are kept inside it.
enum BarPlate {
    /// How far the plate is set in from each side of the bar's strip.
    static let gap: CGFloat = 14
    /// How far a floating plate stands off the frame's edge.
    static let float: CGFloat = 5

    /// The outline for a bar on `edge`, or nil when the bar is a plain strip.
    static func style(_ viewModel: BarViewModel, edge: BarEdge) -> PanelStyle? {
        guard viewModel.appearance.panelShape else { return nil }
        let side: OverlayEdge = edge == .top ? .top : .bottom
        // Without the frame there is nothing to hang from: the plate floats.
        var style = viewModel.panelStyle(for: side) ?? {
            var floating = viewModel.panelStyle(for: side, surface: PanelSurfaceSettings(radius: 14))
            floating.attachment = .none
            floating.filletRadius = 0
            return floating
        }()
        // fillets no wider than the gap they curve across
        style.filletRadius = min(style.filletRadius, gap)
        // too thin to bow like a menu's horizon; Dusk's ends finish in stars
        style.limb = 0
        if Dusk.isDusk(viewModel.theme) { style.spike = Dusk.barSpike }
        return style
    }

    /// The plate inside the bar's strip `bar`.
    static func rect(in bar: CGRect, edge: BarEdge, style: PanelStyle) -> CGRect {
        var plate = bar.insetBy(dx: gap, dy: 0)
        guard style.attachment == .none else { return plate }
        switch edge {
        case .top: plate.size.height -= float
        case .bottom: plate.origin.y += float; plate.size.height -= float
        }
        return plate
    }

    static func path(in bar: CGRect, edge: BarEdge, style: PanelStyle) -> CGPath {
        PanelGeometry.path(in: rect(in: bar, edge: edge, style: style), style: style)
    }

    /// Room to keep the widgets inside the plate and clear of its corners.
    static func insets(edge: BarEdge, style: PanelStyle) -> (side: CGFloat, top: CGFloat, bottom: CGFloat) {
        let corner = max(style.notch, style.cut, style.hud, style.radius * 0.4)
        let off = style.attachment == .none ? float : 0
        let side = style.spike > 0 ? gap + PanelGeometry.spikeLength(style) - 6 : gap + min(corner, 16) * 0.6
        return (side, edge == .top ? off : 0, edge == .bottom ? off : 0)
    }
}

// MARK: - the plate's chrome

/// The bar cut as a panel, dressed as the theme's menus are: the same chrome
/// view on its plate — Arcane's breathing outline and motes, Eclipse's moonlit
/// hairline, corona, constellation and beads of sunlight, Neon's doubled tube,
/// scanlines and tape glitches — and, for Eclipse
/// with its sky up, the sky's ring of sunlight washing across it as it rolls
/// past (`SunSweep`).
struct BarChrome: NSViewRepresentable {
    let style: PanelStyle
    let edge: BarEdge
    let theme: Theme

    /// Whether the theme has menu chrome for the plate (and so no bar trim).
    static func dresses(_ theme: Theme) -> Bool {
        Arcane.isArcane(theme) || Eclipse.isEclipse(theme) || Neon.isNeon(theme) || Dusk.isDusk(theme)
            || Astral.isAstral(theme)
    }

    func makeNSView(context: Context) -> NSView { BarChromeView(style: style, edge: edge, theme: theme) }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class BarChromeView: NSView {
    private let chrome: (NSView & ThemeChrome)?
    private let sweep: SunSweep?
    private let style: PanelStyle
    private let edge: BarEdge
    private var powered = false

    init(style: PanelStyle, edge: BarEdge, theme: Theme) {
        self.style = style
        self.edge = edge
        if Eclipse.isEclipse(theme) {
            let eclipse = EclipseChromeView(frame: .zero)
            eclipse.compact = true
            chrome = eclipse
            sweep = SunSweep()
        } else if Arcane.isArcane(theme) {
            chrome = ArcaneChromeView(frame: .zero)
            sweep = nil
        } else if Dusk.isDusk(theme) {
            // Dusk: the menus' outline, breath and gusts, the sky left to
            // the bar's own background
            let dusk = DuskChromeView(frame: .zero)
            dusk.compact = true
            chrome = dusk
            sweep = nil
        } else if Astral.isAstral(theme) {
            let astral = AstralChromeView(frame: .zero)
            astral.compact = true
            chrome = astral
            sweep = nil
        } else if Neon.isNeon(theme) {
            let neon = NeonChromeView(frame: .zero)
            neon.compact = true
            chrome = neon
            sweep = nil
        } else {
            chrome = nil
            sweep = nil
        }
        super.init(frame: .zero)
        wantsLayer = true
        if let sweep { layer?.addSublayer(sweep.layer) }
        if let chrome { addSubview(chrome) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard bounds.width > 0 else { return }
        let plate = BarPlate.rect(in: bounds, edge: edge, style: style)
        chrome?.frame = plate
        chrome?.fit(size: plate.size, style: style)
        sweep?.fit(plate: plate, in: bounds, outline: PanelGeometry.path(in: plate, style: style))
        if !powered {
            powered = true
            chrome?.powerOn()
        }
        follow()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        follow()
    }

    /// Time the sweep to where the plate is on its display.
    private func follow() {
        guard let sweep, let window, let screen = window.screen, bounds.width > 0 else { return }
        let plate = BarPlate.rect(in: bounds, edge: edge, style: style)
        sweep.follow(plateOnScreen: window.convertToScreen(convert(plate, to: nil)), screen: screen)
    }
}

/// The Eclipse sky's ring of sunlight, crossing the bar.
///
/// Every ten seconds of the sky's clock the diamond ring flashes and a ring of
/// light rolls out from the sun, washing each slate gold as it passes (lwp's
/// `eclipse` shader: the front is `fract(t / 10) * 5.2` from the sun, fading
/// over the last 40% of the cycle). The plate is a slate too: worked out from
/// the same clock, a band of gold crosses it as the front does — from the end
/// nearer the sun to the further one — with a glint on the corner it reaches
/// first.
final class SunSweep {
    let layer = CALayer()
    /// The plate's shape, which the band is cut to.
    private let clip = CALayer()
    private let band = CAGradientLayer()
    private let mask = CAShapeLayer()
    /// The same light on the plate's rim, brighter: the edge catches it.
    private let rimClip = CALayer()
    private let rimBand = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    private let glint = CALayer()
    private var timer: Recurring?
    private var plate: CGRect = .zero
    private var placed: (CGRect, CGRect)?
    /// The display's height, which the sky's units are measured against.
    private var screenHeight: CGFloat = 1000

    init() {
        mask.fillColor = NSColor.black.cgColor
        clip.mask = mask
        layer.addSublayer(clip)
        clip.addSublayer(band)
        band.startPoint = CGPoint(x: 0, y: 0.5)
        band.endPoint = CGPoint(x: 1, y: 0.5)
        // a soft fall-off either side of a warm crest
        band.colors = [0, 0.1, 0.26, 0.4, 0.26, 0.1, 0].enumerated().map { index, alpha in
            (index == 3 ? NSColor(red: 1, green: 0.93, blue: 0.78, alpha: 1) : Eclipse.gold).withAlphaComponent(alpha).cgColor
        }
        band.locations = [0, 0.2, 0.38, 0.5, 0.62, 0.8, 1]
        band.opacity = 0
        rimMask.fillColor = NSColor.black.cgColor
        rimClip.mask = rimMask
        layer.addSublayer(rimClip)
        rimClip.addSublayer(rimBand)
        rimBand.startPoint = CGPoint(x: 0, y: 0.5)
        rimBand.endPoint = CGPoint(x: 1, y: 0.5)
        rimBand.colors = [Eclipse.gold.withAlphaComponent(0).cgColor, Eclipse.gold.cgColor, NSColor.white.cgColor,
                          Eclipse.gold.cgColor, Eclipse.gold.withAlphaComponent(0).cgColor]
        rimBand.locations = [0, 0.3, 0.5, 0.7, 1]
        rimBand.opacity = 0
        glint.contents = Arcane.twinkle
        glint.bounds = CGRect(x: 0, y: 0, width: 26, height: 26)
        glint.opacity = 0
        layer.addSublayer(glint)
    }

    func fit(plate: CGRect, in bounds: CGRect, outline: CGPath) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.plate = plate
        layer.frame = bounds
        clip.frame = plate
        rimClip.frame = plate
        var offset = CGAffineTransform(translationX: -plate.minX, y: -plate.minY)
        mask.path = outline.copy(using: &offset)
        rimMask.path = mask.path?.copy(strokingWithWidth: 1.6, lineCap: .round, lineJoin: .round, miterLimit: 4)
        CATransaction.commit()
    }

    /// The front's path across the plate, from its clock; re-timed when the
    /// plate or the display changes.
    func follow(plateOnScreen rect: CGRect, screen: NSScreen) {
        guard placed.map({ $0 != (rect, screen.frame) }) ?? true else { return }
        placed = (rect, screen.frame)
        timer = nil
        guard let clock = SlateSky.clock() else { return }
        let f = screen.frame
        screenHeight = f.height
        let aspect = f.width / max(f.height, 1)
        func sky(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ((x - f.minX) / f.width - 0.5) * aspect * 2, y: ((y - f.minY) / f.height - 0.5) * 2)
        }
        // the sun, as the shader places it
        let place = SlateSky.sun(in: clock.name)
        let sun = CGPoint(x: aspect * place.x, y: place.y)
        let left = sky(rect.minX, rect.midY), right = sky(rect.maxX, rect.midY)
        let dl = hypot(left.x - sun.x, left.y - sun.y), dr = hypot(right.x - sun.x, right.y - sun.y)
        // seconds into each ten-second cycle that the front reaches each end
        let speed: CGFloat = 0.52
        let first = Double(min(dl, dr) / speed), last = Double(max(dl, dr) / speed)
        guard first < 10 else { return }
        let fromRight = dr < dl
        // how bright the ring still is by then
        let middle = (first + last) / 2 / 10
        let strength = Float(1 - Self.smoothstep(0.6, 1, middle))
        guard strength > 0.05 else { return }
        let duration = max(0.5, min(last, 10) - first)

        let t = Double(SlateSky.time(clock))
        var next = (t / 10).rounded(.down) * 10 + first
        if next < t + 0.05 { next += 10 }
        timer = Recurring(every: 10, after: next - t) { [weak self] in
            self?.sweep(fromRight: fromRight, duration: duration, strength: strength)
        }
    }

    private static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let c = min(1, max(0, (x - a) / (b - a)))
        return c * c * (3 - 2 * c)
    }

    private func sweep(fromRight: Bool, duration: Double, strength: Float) {
        guard plate.width > 0 else { return }
        // a band about as wide as the shader's (0.22 of the sky's units),
        // carried across the plate
        let width = max(120, 0.22 * screenHeight)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        band.bounds = CGRect(x: 0, y: 0, width: width, height: plate.height)
        rimBand.bounds = CGRect(x: 0, y: 0, width: width * 0.6, height: plate.height)
        glint.position = CGPoint(x: fromRight ? plate.maxX - 4 : plate.minX + 4, y: plate.maxY - 3)
        CATransaction.commit()
        let near = -width / 2, far = plate.width + width / 2
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: CGPoint(x: fromRight ? far : near, y: plate.height / 2))
        move.toValue = NSValue(point: CGPoint(x: fromRight ? near : far, y: plate.height / 2))
        move.duration = duration
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, strength, strength, 0].map { NSNumber(value: $0) }
        show.keyTimes = [0, 0.08, 0.9, 1]
        show.duration = duration
        for layer in [band, rimBand] {
            layer.add(move, forKey: "sweep")
            layer.add(show, forKey: "show")
        }
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.values = [0, strength, 0]
        flash.keyTimes = [0, 0.25, 1]
        flash.duration = 0.8
        glint.add(flash, forKey: "glint")
        let turn = CABasicAnimation(keyPath: "transform.rotation")
        turn.fromValue = 0
        turn.toValue = CGFloat.pi / 3
        turn.duration = 0.8
        glint.add(turn, forKey: "turn")
    }
}
