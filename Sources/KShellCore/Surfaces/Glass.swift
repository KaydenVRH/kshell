import AppKit
import QuartzCore
import SwiftUI

/// What the shell's surfaces are made of.
///
/// `material` is the system's HUD material, as it always was. `clear`
/// (`[theme] glass = "clear"`) is glass: the same window-server blur, but
/// without the grey the material lays over it, with the colour behind turned
/// up, so the wallpaper shows through bright and saturated the way a blurred
/// Zed or kitty window does. Over it every panel and the bar gets a pane's
/// shine: a specular rim brightest along the top, a dark bevel just inside it
/// so the pane has thickness, the theme's colours caught in the edge, a sheen
/// over the top, two reflected streaks across a corner, and a glint that
/// sweeps across as a panel opens.
///
/// Cheap on purpose. The blur is the material's own backdrop (sampled at a
/// quarter scale, done by the window server); the shine is one bitmap per
/// surface, drawn when its size changes, so compositing it costs one textured
/// quad — no masks or gradients re-evaluated each frame over a live wallpaper.
/// The glint is a one-shot that is hidden, mask and all, between sweeps.
public enum Glass {
    public enum Mode: String { case material, clear }

    public private(set) static var mode: Mode = .material
    static var clear: Bool { mode == .clear }

    /// The backdrop in clear mode: a lighter blur than the material's 30, so
    /// shapes behind still read through it, and much more colour.
    static let blurRadius: CGFloat = 22
    static let saturation: CGFloat = 2.1
    /// The scale the backdrop samples at (the material uses 1/8).
    static let backdropScale: CGFloat = 0.25

    /// The specular colour: the theme's text colour pushed most of the way to
    /// white, so the shine belongs to the palette.
    static var specular = NSColor.white
    /// The two colours caught in the edge.
    static var edgeColours: (NSColor, NSColor) = (.white, .white)
    /// A light ground (Paper): the bevel would read as dirt, so it is left off.
    static var light = false

    private static let views = NSHashTable<ShellGlassView>.weakObjects()

    static func update(for theme: Theme) {
        let next: Mode = theme.glass == "clear" ? .clear : .material
        let ink = theme.foreground?.nsColor ?? .white
        specular = ink.blended(withFraction: 0.7, of: .white) ?? .white
        let accent: NSColor = theme.accent?.nsColor ?? .white
        edgeColours = (accent, theme.highlight?.nsColor ?? accent)
        if let ground = theme.background?.nsColor.usingColorSpace(.sRGB) {
            let r: CGFloat = 0.2126 * ground.redComponent
            let g: CGFloat = 0.7152 * ground.greenComponent
            let b: CGFloat = 0.0722 * ground.blueComponent
            light = r + g + b > 0.55
        }
        guard next != mode else { return }
        mode = next
        for view in views.allObjects { view.retune() }
    }

    fileprivate static func register(_ view: ShellGlassView) { views.add(view) }
}

// MARK: - the backdrop

/// The shell's glass view: the HUD material, retuned into clear glass while
/// `Glass.clear`. Every surface makes its glass from this.
///
/// The material is a backdrop layer (blur, saturate) under a grey `fill`, a
/// `tone` lightening it and a faint `desktop tint`; clear glass hides those
/// three and opens the backdrop up. AppKit rebuilds the tree now and then
/// (appearance, key state), so it is retuned whenever it may have been.
final class ShellGlassView: NSVisualEffectView {
    /// The backdrop last tuned, and for which mode — retuning is skipped when
    /// nothing has changed, so calling it every layout costs nothing.
    private weak var tunedBackdrop: CALayer?
    private var tunedMode: Glass.Mode?
    /// The material's own settings, to put back for `material`.
    private var original: (radius: Any?, saturation: Any?, scale: Any?)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        Glass.register(self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        retune()
    }

    override func updateLayer() {
        super.updateLayer()
        retune()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        retune()
        // the tree is sometimes built a beat after the view lands
        DispatchQueue.main.async { [weak self] in self?.retune() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        tunedBackdrop = nil
        DispatchQueue.main.async { [weak self] in self?.retune() }
    }

    func retune() {
        guard let root = layer else { return }
        let layers = (root.sublayers ?? []).flatMap { [$0] + ($0.sublayers ?? []) }
        guard let backdrop = layers.first(where: {
            $0.name == "backdrop" || String(describing: type(of: $0)).contains("Backdrop")
        }) else { return }
        let mode = Glass.mode
        if backdrop === tunedBackdrop, tunedMode == mode { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if backdrop !== tunedBackdrop {
            original = (backdrop.value(forKeyPath: "filters.gaussianBlur.inputRadius"),
                        backdrop.value(forKeyPath: "filters.colorSaturate.inputAmount"),
                        backdrop.value(forKey: "scale"))
        }
        for veil in layers where ["fill", "tone", "desktop tint"].contains(veil.name ?? "") {
            veil.isHidden = mode == .clear
        }
        switch mode {
        case .clear:
            backdrop.setValue(Glass.blurRadius, forKeyPath: "filters.gaussianBlur.inputRadius")
            backdrop.setValue(Glass.saturation, forKeyPath: "filters.colorSaturate.inputAmount")
            backdrop.setValue(Glass.backdropScale, forKey: "scale")
        case .material:
            if let original {
                if let v = original.radius { backdrop.setValue(v, forKeyPath: "filters.gaussianBlur.inputRadius") }
                if let v = original.saturation { backdrop.setValue(v, forKeyPath: "filters.colorSaturate.inputAmount") }
                if let v = original.scale { backdrop.setValue(v, forKey: "scale") }
            }
        }
        tunedBackdrop = backdrop
        tunedMode = mode
    }
}

// MARK: - the shine

/// A pane's shine over a surface's outline: one bitmap, redrawn when the size
/// settles, plus a glint that sweeps across on demand.
///
/// The bitmap is never stretched: while a panel grows or shrinks it is hidden
/// (a rim drawn for one size, stretched to another, shows as stray arcs of
/// light), and once the size holds still it is redrawn and fades in.
final class GlassShine {
    /// Holds the shine; add it over the surface's content.
    let layer = CALayer()
    /// The bitmap.
    private let pane = CALayer()
    private let glintClip = CALayer()
    private let glintMask = CAShapeLayer()
    private let glint = CAGradientLayer()

    private var path: CGPath?
    private var size: CGSize = .zero
    private var drawnSize: CGSize = .zero
    private var scale: CGFloat = 2
    private var pending: DispatchWorkItem?
    /// Short surfaces (the bar) get a deeper sheen and fewer streaks.
    private var compact: Bool { size.height < 60 }

    init() {
        let still: [String: CAAction] = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(),
                                         "opacity": NSNull(), "hidden": NSNull()]
        layer.actions = still
        pane.actions = still
        pane.opacity = 0
        layer.addSublayer(pane)
        glintClip.actions = still
        glint.actions = still
        glintClip.mask = glintMask
        glintClip.isHidden = true
        glintClip.addSublayer(glint)
        layer.addSublayer(glintClip)
        let white = Glass.specular
        glint.colors = [white.withAlphaComponent(0).cgColor, white.withAlphaComponent(0.1).cgColor,
                        white.withAlphaComponent(0.22).cgColor, white.withAlphaComponent(0.1).cgColor,
                        white.withAlphaComponent(0).cgColor]
        glint.locations = [0, 0.38, 0.5, 0.62, 1]
        glint.startPoint = CGPoint(x: 0, y: 0.5)
        glint.endPoint = CGPoint(x: 1, y: 0.5)
    }

    /// Fit to `bounds` (in the layer's parent) with the surface's outline (in
    /// `bounds`' own coordinates). Called every frame of an opening, it
    /// stretches the last bitmap and redraws once the size holds still.
    func fit(_ bounds: CGRect, outline: CGPath, scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer.frame = bounds
        pane.frame = CGRect(origin: .zero, size: bounds.size)
        glintClip.frame = CGRect(origin: .zero, size: bounds.size)
        glintMask.frame = glintClip.bounds
        glintMask.path = outline
        path = outline
        size = bounds.size
        self.scale = scale
        pending?.cancel()
        guard size.width > 2, size.height > 2 else {
            pane.opacity = 0
            return
        }
        if size == drawnSize, pane.contents != nil {
            pane.opacity = 1
            return
        }
        // moving: out of sight until it settles
        pane.opacity = 0
        let work = DispatchWorkItem { [weak self] in self?.redraw() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07, execute: work)
    }

    private func redraw() {
        guard let path, size.width > 2, size.height > 2,
              let image = Self.draw(size: size, outline: path, scale: scale, compact: compact) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pane.contents = image
        pane.contentsScale = scale
        pane.opacity = 1
        CATransaction.commit()
        drawnSize = size
        guard !Motion.reduced else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.2
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pane.add(fade, forKey: "in")
    }

    /// A band of light sweeping across the pane, leading corner to trailing.
    func sweep(delay: TimeInterval = 0, duration: TimeInterval = 0.75, strength: Float = 1) {
        guard !Motion.reduced, size.width > 20 else { return }
        let width = max(90, min(size.width * 0.45, 240))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glint.removeAnimation(forKey: "sweep")
        glint.bounds = CGRect(x: 0, y: 0, width: width, height: hypot(size.width, size.height) * 1.2)
        // leaning, like light off a pane
        glint.setAffineTransform(CGAffineTransform(rotationAngle: -.pi / 7))
        glint.opacity = strength
        glintClip.isHidden = false
        CATransaction.commit()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glint.position = CGPoint(x: size.width + width, y: size.height / 2)
        CATransaction.commit()

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self?.glintClip.isHidden = true
            CATransaction.commit()
        }
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = -width
        move.toValue = size.width + width
        move.duration = duration
        move.beginTime = CACurrentMediaTime() + delay
        move.fillMode = .backwards
        move.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.1, 0.25, 1)
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        glint.add(move, forKey: "sweep")
        CATransaction.commit()
    }

    // MARK: drawing

    static func draw(size: CGSize, outline: CGPath, scale: CGFloat, compact: Bool) -> CGImage? {
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, width * height < 40_000_000,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        let box = CGRect(origin: .zero, size: size)
        let white = Glass.specular
        let (accent, glow) = Glass.edgeColours
        func gradient(_ stops: [(NSColor, CGFloat, CGFloat)]) -> CGGradient? {
            CGGradient(colorsSpace: space,
                       colors: stops.map { $0.0.withAlphaComponent($0.1).cgColor } as CFArray,
                       locations: stops.map(\.2))
        }
        /// Fill `width` of the outline's stroke (half of it inside) with `body`.
        func edge(_ lineWidth: CGFloat, _ body: () -> Void) {
            ctx.saveGState()
            ctx.addPath(outline)
            ctx.setLineWidth(lineWidth)
            ctx.setLineJoin(.round)
            ctx.replacePathWithStrokedPath()
            ctx.clip()
            body()
            ctx.restoreGState()
        }
        let top = CGPoint(x: 0, y: box.maxY), foot = CGPoint(x: 0, y: box.minY)

        ctx.addPath(outline)
        ctx.clip()

        // the sheen: the top of the pane catching the light
        let depth = compact ? size.height : min(max(size.height * 0.42, 60), 260)
        if let sheen = gradient([(white, compact ? 0.13 : 0.11, 0), (white, compact ? 0.05 : 0.04, 0.4),
                                 (white, 0, 1)]) {
            ctx.drawLinearGradient(sheen, start: top, end: CGPoint(x: 0, y: box.maxY - depth), options: [])
        }
        // light off whatever it stands on, faint along the foot
        if !compact, let floor = gradient([(white, 0.045, 0), (white, 0, 1)]) {
            ctx.drawLinearGradient(floor, start: foot, end: CGPoint(x: 0, y: min(box.minY + 70, box.midY)), options: [])
        }
        // two reflected streaks across the top leading corner
        let reach = compact ? min(size.width * 0.5, 220) : min(max(size.width, size.height) * 0.9, 520)
        if let streaks = gradient([
            (white, 0, 0), (white, 0, 0.16), (white, compact ? 0.06 : 0.075, 0.22), (white, 0, 0.3),
            (white, 0, 0.36), (white, compact ? 0.035 : 0.05, 0.385), (white, 0, 0.42), (white, 0, 1),
        ]) {
            ctx.drawLinearGradient(streaks, start: CGPoint(x: box.minX, y: box.maxY),
                                   end: CGPoint(x: box.minX + reach, y: box.maxY - reach), options: [])
        }

        // the theme's colours caught in the edge, soft toward the middle
        if let tint = gradient([(accent, 1, 0), (glow, 0.8, 0.55), (accent, 0.4, 1)]) {
            for (lineWidth, alpha) in compact ? [(10.0, 0.04), (5.0, 0.06)] : [(22.0, 0.03), (12.0, 0.045), (6.0, 0.07)] {
                edge(lineWidth) {
                    ctx.setAlpha(alpha)
                    ctx.drawLinearGradient(tint, start: CGPoint(x: box.minX, y: box.maxY),
                                           end: CGPoint(x: box.maxX, y: box.minY), options: [])
                    ctx.setAlpha(1)
                }
            }
        }
        // the bevel: a dark line just inside the rim, so the pane has a thickness
        if !Glass.light {
            edge(5) {
                ctx.setFillColor(NSColor.black.withAlphaComponent(0.28).cgColor)
                ctx.fill(box)
            }
        }
        // the rim: brightest along the top, dimmest down the sides, a little
        // light again along the foot
        edge(2.2) {
            if let rim = gradient([(white, 0.62, 0), (white, 0.2, compact ? 0.5 : 0.18), (white, 0.07, 0.7),
                                   (white, 0.24, 1)]) {
                ctx.drawLinearGradient(rim, start: top, end: foot, options: [])
            }
            // a hot spot on the top edge, toward the leading corner
            if let spot = gradient([(white, 0.75, 0), (white, 0, 1)]) {
                let centre = CGPoint(x: box.minX + min(size.width * 0.22, 140), y: box.maxY)
                ctx.drawRadialGradient(spot, startCenter: centre, startRadius: 0, endCenter: centre,
                                       endRadius: min(size.width * 0.3, 220), options: [])
            }
        }
        return ctx.makeImage()
    }
}

// MARK: - the bar

/// The bar's pane of glass: the shine cut to the plate (or the whole strip),
/// with a glint across it now and then — in step with the calm themes' light
/// along the foot.
struct GlassBarShine: NSViewRepresentable {
    let style: PanelStyle?
    let edge: BarEdge

    func makeNSView(context: Context) -> NSView { GlassBarShineView(style: style, edge: edge) }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class GlassBarShineView: NSView {
    private let shine = GlassShine()
    private let style: PanelStyle?
    private let edge: BarEdge
    private var recurring: [Recurring] = []

    init(style: PanelStyle?, edge: BarEdge) {
        self.style = style
        self.edge = edge
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(shine.layer)
        let period = Calm.driftPeriod
        recurring = [Recurring(every: period, after: Recurring.untilNext(period)) { [weak self] in
            self?.shine.sweep(duration: 1.4, strength: 0.8)
        }]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard bounds.width > 0 else { return }
        let plate = style.map { BarPlate.rect(in: bounds, edge: edge, style: $0) } ?? bounds
        let local = CGRect(origin: .zero, size: plate.size)
        let outline = style.map { PanelGeometry.path(in: local, style: $0) } ?? CGPath(rect: local, transform: nil)
        shine.fit(plate, outline: outline, scale: window?.backingScaleFactor ?? 2)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
        guard window != nil else { return }
        shine.sweep(delay: 0.25, duration: 1.1)
    }
}
