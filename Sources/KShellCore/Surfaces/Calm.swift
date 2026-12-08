import AppKit
import QuartzCore
import SwiftUI

/// The calm themes — Dusk, Paper and Moss — and the look they share.
///
/// Everyday themes: as quick as Solitude, but warm. Each has two colours that
/// meet — its accent running into its highlight (lavender into peach, rust
/// into ink teal, sage into terracotta) — and they meet everywhere: along the
/// bar's foot, round the menus' rims, in the armed row's pill. Panels are
/// plain soft rectangles. They open in about a seventh of a second, rising a
/// few points and growing out of 96% with the smallest overshoot, and close
/// faster still. Nothing glows for long; the wallpapers move slowly enough to
/// read as pictures. On the dark ones (Dusk, Moss) a few fireflies drift up
/// after the pointer, the menus open under an evening glaze with the first
/// stars coming out in their top corner, and once every `driftPeriod` a soft
/// light glides along the bar's foot and round the focused window, the two in
/// step so the displays rest in between.
///
/// A theme wears it by its name (`Dusk`, `Paper`, `Moss`) or with
/// `effects = "calm"`, so any palette of your own can have it too. Paper is
/// light: everything here tints from the theme's own foreground, never white.
public enum Calm {
    public private(set) static var active = false
    /// The theme's accent: lavender, rust, sage.
    static var accent = NSColor(red: 0.70, green: 0.62, blue: 0.95, alpha: 1)
    /// The colour it runs into (the highlight): peach, ink teal, terracotta.
    static var glow = NSColor(red: 0.96, green: 0.68, blue: 0.54, alpha: 1)
    /// The ground (the theme's background, opaque).
    static var ground = NSColor(red: 0.086, green: 0.071, blue: 0.165, alpha: 1)
    /// The text colour.
    static var ink = NSColor(red: 0.89, green: 0.86, blue: 0.95, alpha: 1)

    /// Whether the ground is light (Paper).
    static var light: Bool {
        let c = ground.usingColorSpace(.sRGB) ?? ground
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent > 0.55
    }

    /// The kit's motion: quick, with the smallest bounce.
    static let snap = Animation.spring(response: 0.2, dampingFraction: 0.8)

    /// How often a light glides along the bar and round the focused window.
    static let driftPeriod: TimeInterval = 26

    /// Fireflies after the pointer: soft specks of the glow and the accent
    /// drifting up and fading, slowly, a few at a time.
    static func fireflies(rate: Float, velocity: CGFloat, lifetime: Float, scale: CGFloat) -> [CAEmitterCell] {
        let gold = NSColor(red: 0.92, green: 0.79, blue: 0.50, alpha: 1)
        return [(glow, Float(0.5)), (gold, Float(0.3)), (accent, Float(0.2))].map { colour, share in
            let cell = Arcane.cell(Arcane.mote, colour: colour, birthRate: rate * share, lifetime: lifetime,
                                   velocity: velocity, scale: scale)
            cell.emissionRange = .pi * 2
            cell.yAcceleration = velocity * 0.5
            cell.xAcceleration = 0
            cell.spin = 0
            cell.spinRange = 0
            cell.scaleSpeed = 0
            cell.alphaRange = 0.4
            cell.alphaSpeed = -0.9 / lifetime
            return cell
        }
    }

    static let names: Set<String> = ["dusk", "paper", "moss"]

    public static func isCalm(_ theme: Theme) -> Bool {
        theme.effects == "calm" || names.contains(theme.name?.lowercased() ?? "")
    }

    /// Follow the theme; true when it has just been switched to.
    @discardableResult
    static func update(for theme: Theme) -> Bool {
        let was = active
        active = isCalm(theme)
        if let colour = theme.accent?.nsColor { accent = colour }
        if let colour = theme.highlight?.nsColor { glow = colour }
        if let colour = theme.background?.nsColor { ground = colour.withAlphaComponent(1) }
        if let colour = theme.foreground?.nsColor { ink = colour }
        return active && !was
    }

    /// A line in the accent running into the glow: a gradient masked by a
    /// stroked path.
    final class GradientLine {
        let layer = CAGradientLayer()
        let mask = CAShapeLayer()

        init(width: CGFloat, colours: [NSColor], start: CGPoint = CGPoint(x: 0, y: 0.5),
             end: CGPoint = CGPoint(x: 1, y: 0.5)) {
            layer.colors = colours.map(\.cgColor)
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
            mask.frame = bounds
            mask.path = path
        }
    }
}

// MARK: - menus

/// Over a calm menu: a hairline round its outline, the accent at the top
/// leading corner running into the glow and fading toward the foot, and a
/// short lip of colour along the top, which draws out from the middle as the
/// panel arrives.
final class CalmChromeView: NSView, ThemeChrome {
    private let rim = Calm.GradientLine(width: 1, colours: [
        Calm.accent.withAlphaComponent(0.55), Calm.glow.withAlphaComponent(0.32), Calm.accent.withAlphaComponent(0.1),
    ], start: CGPoint(x: 0, y: 1), end: CGPoint(x: 0.8, y: 0))
    private let lip = Calm.GradientLine(width: 2, colours: [
        Calm.accent.withAlphaComponent(0), Calm.accent, Calm.glow, Calm.glow.withAlphaComponent(0),
    ])
    /// The evening over the top of the panel: the accent, warming toward the
    /// glow at the trailing side, gone a third of the way down.
    private let glaze = CAGradientLayer()
    private let glazeMask = CAShapeLayer()
    /// The first stars, in the top trailing corner (dark themes only).
    private var stars: [CALayer] = []
    /// A pane's shine, when the theme's surfaces are clear glass.
    private let shine: GlassShine? = Glass.clear ? GlassShine() : nil
    /// Where they sit from the top trailing corner, and how big and bright.
    private static let starField: [(dx: CGFloat, dy: CGFloat, size: CGFloat, alpha: Float)] = [
        (-26, -6, 2.2, 0.85), (-47, -11, 1.4, 0.55), (-70, -5, 1.6, 0.6), (-38, -16, 1.1, 0.4), (-92, -10, 1.2, 0.45),
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        glaze.type = .radial
        glaze.colors = [Calm.glow.withAlphaComponent(Calm.light ? 0.08 : 0.09).cgColor,
                        Calm.accent.withAlphaComponent(Calm.light ? 0.05 : 0.07).cgColor,
                        Calm.accent.withAlphaComponent(0).cgColor]
        glaze.locations = [0, 0.4, 1]
        glaze.startPoint = CGPoint(x: 0.85, y: 1)
        glaze.endPoint = CGPoint(x: 0, y: 0.25)
        glazeMask.fillColor = NSColor.black.cgColor
        glaze.mask = glazeMask
        if let shine { layer?.addSublayer(shine.layer) }
        layer?.addSublayer(glaze)
        layer?.addSublayer(rim.layer)
        lip.layer.locations = [0, 0.3, 0.7, 1]
        layer?.addSublayer(lip.layer)
        if !Calm.light {
            stars = Self.starField.enumerated().map { index, star in
                let dot = CALayer()
                dot.bounds = CGRect(x: 0, y: 0, width: star.size, height: star.size)
                dot.cornerRadius = star.size / 2
                dot.backgroundColor = (index == 0 ? Calm.glow : index % 2 == 0 ? Calm.ink : Calm.accent).cgColor
                dot.shadowColor = dot.backgroundColor
                dot.shadowRadius = star.size * 1.2
                dot.shadowOpacity = 0.9
                dot.shadowOffset = .zero
                dot.opacity = star.alpha
                layer?.addSublayer(dot)
                return dot
            }
        }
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
        shine?.fit(bounds, outline: style.map { PanelGeometry.path(in: bounds, style: $0) } ?? CGPath(rect: bounds, transform: nil),
                   scale: window?.backingScaleFactor ?? 2)
        glaze.frame = bounds
        glazeMask.frame = bounds
        glazeMask.path = edge
        for (dot, star) in zip(stars, Self.starField) {
            dot.position = CGPoint(x: bounds.maxX + star.dx, y: bounds.maxY + star.dy)
            dot.isHidden = size.width < 200 || size.height < 80
        }
        // the lip: the middle half of the top edge, just inside it
        let span = min(160, size.width * 0.5)
        let lipPath = CGMutablePath()
        lipPath.move(to: CGPoint(x: bounds.midX - span / 2, y: bounds.maxY - 1.5))
        lipPath.addLine(to: CGPoint(x: bounds.midX + span / 2, y: bounds.maxY - 1.5))
        lip.fit(CGRect(x: bounds.midX - span / 2, y: 0, width: span, height: size.height),
                path: lipPath.copy(using: [CGAffineTransform(translationX: -(bounds.midX - span / 2), y: 0)])!)
    }

    func powerOn() {
        lip.layer.removeAllAnimations()
        guard !Motion.reduced else { return }
        // once the panel has settled and its shine is in
        shine?.sweep(delay: 0.22, duration: 0.7)
        let grow = CABasicAnimation(keyPath: "transform.scale.x")
        grow.fromValue = 0.05
        grow.toValue = 1
        grow.duration = 0.22
        grow.beginTime = CACurrentMediaTime() + 0.04
        grow.fillMode = .backwards
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        lip.layer.add(grow, forKey: "grow")

        // the stars come out one by one as the panel settles, the brightest
        // first, each with a single soft twinkle
        let now = CACurrentMediaTime()
        for (index, (dot, star)) in zip(stars, Self.starField).enumerated() {
            let out = CAKeyframeAnimation(keyPath: "opacity")
            out.values = [0, star.alpha * 1.25, star.alpha]
            out.keyTimes = [0, 0.45, 1]
            out.duration = 0.5
            out.beginTime = now + 0.08 + Double(index) * 0.07
            out.fillMode = .backwards
            out.timingFunction = CAMediaTimingFunction(name: .easeOut)
            dot.add(out, forKey: "out")
        }
    }
}

// MARK: - the frame

/// Over the frame, per display: a faint hairline round the opening, and the
/// accent running into the glow round its top leading corner. Nothing moves.
final class CalmFramePanel: FrameOverlayPanel {
    init(screen: NSScreen, inset: CGFloat, radius: CGFloat) {
        super.init(screen: screen)

        let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        root.wantsLayer = true
        contentView = root
        let bounds = root.bounds
        let opening = bounds.insetBy(dx: inset, dy: inset)

        let edge = CAShapeLayer()
        edge.frame = bounds
        edge.path = CGPath(roundedRect: opening, cornerWidth: radius, cornerHeight: radius, transform: nil)
        edge.fillColor = nil
        edge.strokeColor = Calm.accent.withAlphaComponent(Calm.light ? 0.28 : 0.16).cgColor
        edge.lineWidth = 1
        root.layer?.addSublayer(edge)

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
        let mark = Calm.GradientLine(width: 1.5, colours: [
            Calm.accent.withAlphaComponent(0), Calm.accent, Calm.glow, Calm.glow.withAlphaComponent(0),
        ], start: CGPoint(x: 0, y: 0), end: CGPoint(x: 1, y: 0.75))
        mark.layer.locations = [0, 0.3, 0.6, 1]
        mark.fit(box, path: path.copy(using: [CGAffineTransform(translationX: -box.minX, y: -box.minY)])!)
        root.layer?.addSublayer(mark.layer)
    }
}

// MARK: - the bar

/// Along the bar's foot: the accent running into the glow, fading out.
struct CalmBarTrim: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { CalmBarTrimView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class CalmBarTrimView: NSView {
    private let line = CAGradientLayer()
    /// A soft light gliding along the foot once a drift: the accent warming
    /// into the glow, a brighter point at its head.
    private let glint = CAGradientLayer()
    private let head = CALayer()
    private var recurring: [Recurring] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        line.colors = [Calm.accent.withAlphaComponent(0.6).cgColor, Calm.glow.withAlphaComponent(0.45).cgColor,
                       Calm.glow.withAlphaComponent(0).cgColor]
        line.locations = [0, 0.35, 1]
        line.startPoint = CGPoint(x: 0, y: 0.5)
        line.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(line)

        glint.colors = [Calm.accent.withAlphaComponent(0).cgColor, Calm.accent.withAlphaComponent(0.7).cgColor,
                        Calm.glow.cgColor]
        glint.locations = [0, 0.6, 1]
        glint.startPoint = CGPoint(x: 0, y: 0.5)
        glint.endPoint = CGPoint(x: 1, y: 0.5)
        glint.opacity = 0
        layer?.addSublayer(glint)
        head.bounds = CGRect(x: 0, y: 0, width: 3, height: 3)
        head.cornerRadius = 1.5
        head.backgroundColor = Calm.glow.cgColor
        head.shadowColor = Calm.glow.cgColor
        head.shadowRadius = 4
        head.shadowOpacity = 1
        head.shadowOffset = .zero
        head.opacity = 0
        layer?.addSublayer(head)

        // a beat before the focused window's, in step on every display
        let period = Calm.driftPeriod
        recurring = [Recurring(every: period, after: Recurring.untilNext(period)) { [weak self] in self?.glide() }]
    }

    private func glide() {
        guard !Motion.reduced, bounds.width > 80 else { return }
        let length = min(200, bounds.width * 0.16)
        let duration = 3.2
        let ease = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.3, 1)
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = -length / 2
        move.toValue = bounds.width + length / 2
        move.duration = duration
        move.timingFunction = ease
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, 1, 1, 0]
        show.keyTimes = [0, 0.12, 0.8, 1]
        show.duration = duration
        show.timingFunction = ease
        let group = CAAnimationGroup()
        group.animations = [move, show]
        group.duration = duration
        group.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        glint.add(group, forKey: "glide")

        let headMove = move.copy() as! CABasicAnimation
        headMove.fromValue = 0
        headMove.toValue = bounds.width + length
        let headGroup = group.copy() as! CAAnimationGroup
        headGroup.animations = [headMove, show]
        head.add(headGroup, forKey: "glide")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1)
        let length = min(200, bounds.width * 0.16)
        glint.bounds = CGRect(x: 0, y: 0, width: length, height: 1.5)
        glint.position = CGPoint(x: -length / 2, y: 0.75)
        head.position = CGPoint(x: 0, y: 0.75)
        CATransaction.commit()
    }
}

// MARK: - switching in

/// Switching to a calm theme: a wash of its two colours blooms over each
/// display from the top leading corner and settles away. Half a second.
enum CalmWash {
    private static var panels: [NSPanel] = []

    static func play() {
        guard panels.isEmpty, !Motion.reduced else { return }
        let duration = 0.55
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
            let bounds = root.bounds

            let wash = CAGradientLayer()
            wash.type = .radial
            wash.frame = bounds.insetBy(dx: -bounds.width * 0.6, dy: -bounds.height * 0.6)
                .offsetBy(dx: -bounds.width * 0.5, dy: bounds.height * 0.5)
            wash.colors = [Calm.accent.withAlphaComponent(0.4).cgColor, Calm.glow.withAlphaComponent(0.22).cgColor,
                           Calm.ground.withAlphaComponent(0).cgColor]
            wash.locations = [0, 0.45, 1]
            wash.startPoint = CGPoint(x: 0.5, y: 0.5)
            wash.endPoint = CGPoint(x: 1, y: 1)
            wash.opacity = 0
            root.layer?.addSublayer(wash)
            panel.contentView = root
            panel.orderFrontRegardless()

            let now = CACurrentMediaTime()
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 0]
            fade.keyTimes = [0, 0.25, 1]
            fade.duration = duration
            fade.beginTime = now
            fade.fillMode = .both
            fade.isRemovedOnCompletion = false
            wash.add(fade, forKey: "fade")
            let swell = CABasicAnimation(keyPath: "transform.scale")
            swell.fromValue = 0.6
            swell.toValue = 1.15
            swell.duration = duration
            swell.beginTime = now
            swell.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            swell.fillMode = .both
            swell.isRemovedOnCompletion = false
            wash.add(swell, forKey: "swell")
            return panel
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.1) {
            for panel in panels { panel.orderOut(nil) }
            panels.removeAll()
        }
    }
}

// MARK: - the kit

/// A short capsule of the accent running into the glow.
struct CalmDash: View {
    let palette: KitPalette
    var width: CGFloat = 18
    var height: CGFloat = 2

    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: [palette.accent, palette.highlight], startPoint: .leading, endPoint: .trailing))
            .frame(width: width, height: height)
    }
}

/// The header: the icon on a soft tile washed in both colours, the title in
/// rounded semibold, a faint rule under it all with the two colours at its
/// start.
struct CalmHeader<Trailing: View>: View {
    let icon: String
    let title: String
    var subtitle: String?
    let palette: KitPalette
    let trailing: Trailing

    @State private var arrived = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [palette.accent.opacity(0.26), palette.highlight.opacity(0.16)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(palette.accent.opacity(0.35), lineWidth: 1))
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(palette.accent)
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
                Rectangle().fill(palette.foreground.opacity(0.08)).frame(height: 1)
                CalmDash(palette: palette, width: arrived ? 22 : 0)
            }
            .frame(height: 2)
            .padding(.horizontal, 16)
        }
        .offset(y: arrived ? 0 : 4)
        .opacity(arrived ? 1 : 0)
        .onAppear {
            guard !Motion.reduced else {
                arrived = true
                return
            }
            withAnimation(Calm.snap.delay(0.03)) { arrived = true }
        }
    }
}

/// The armed row: a soft pill washed in the accent, warming toward the glow,
/// gliding row to row.
struct CalmCard: ViewModifier {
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
                            .fill(LinearGradient(colors: [palette.accent.opacity(0.24), palette.highlight.opacity(0.1)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(palette.accent.opacity(0.28), lineWidth: 0.8))
                            .matchedGeometryEffect(id: "kit-armed", in: highlight)
                    }
                }
            }
            .animation(Calm.snap, value: selected)
            .animation(.easeOut(duration: 0.08), value: hovered)
    }
}

/// The icon on a soft tile: quiet at rest; live, filled with both colours.
struct CalmIconBubble: View {
    let symbol: String
    let active: Bool
    let palette: KitPalette
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(active
                      ? AnyShapeStyle(LinearGradient(colors: [palette.accent, palette.highlight],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                      : AnyShapeStyle(palette.accent.opacity(0.1)))
                .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .stroke(palette.accent.opacity(active ? 0 : 0.25), lineWidth: 1))
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundColor(active ? Color(nsColor: Calm.ground) : palette.foreground.opacity(0.85))
        }
        .frame(width: size, height: size)
        .scaleEffect(active ? 1 : 0.96)
        .frame(width: size + 8, height: size + 8)
        .animation(Calm.snap, value: active)
    }
}

/// The toggle: a capsule, filled with the accent while on, its knob
/// stretching a little as it goes.
struct CalmToggle: View {
    let isOn: Bool
    let travelling: Bool
    let palette: KitPalette

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn
                      ? AnyShapeStyle(LinearGradient(colors: [palette.accent, palette.highlight],
                                                     startPoint: .leading, endPoint: .trailing))
                      : AnyShapeStyle(palette.foreground.opacity(0.12)))
            Capsule()
                .fill(isOn ? Color(nsColor: Calm.ground) : palette.foreground.opacity(0.75))
                .frame(width: travelling ? 20 : 15, height: 15)
                .padding(.horizontal, 3)
        }
        .frame(width: 40, height: 21)
        .contentShape(Capsule())
        .animation(Calm.snap, value: isOn)
        .animation(Calm.snap, value: travelling)
    }
}

/// A status word in a soft capsule, a dot of the accent beside it while lit.
struct CalmPill: View {
    let text: String
    let lit: Bool
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(lit ? palette.accent : palette.dim.opacity(0.6))
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 10, weight: .medium, design: .rounded))
        }
        .foregroundColor(lit ? palette.foreground : palette.dim)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(lit ? palette.accent.opacity(0.16) : palette.foreground.opacity(0.06)))
        .animation(Calm.snap, value: lit)
    }
}

/// Keys on soft caps tinted from the text colour, labels quiet beside them.
struct CalmHints: View {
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
                                    .stroke(palette.accent.opacity(0.22), lineWidth: 0.8))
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

/// The empty state: two soft discs of the theme's colours, overlapping.
struct CalmEmpty: View {
    let palette: KitPalette

    var body: some View {
        ZStack {
            Circle().fill(palette.accent.opacity(0.16)).frame(width: 92, height: 92).offset(x: -14, y: 4)
            Circle().fill(palette.highlight.opacity(0.14)).frame(width: 76, height: 76).offset(x: 20, y: -8)
        }
    }
}

/// The theme picker's lettering: the name in rounded semibold, the two
/// colours drawn under it while it's armed.
struct CalmName: View {
    let name: String
    let accent: Color
    let highlight: Color
    let foreground: Color
    let open: Bool

    @State private var drawn = false

    var body: some View {
        Text(name)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(LinearGradient(colors: [foreground, open ? accent : foreground],
                                            startPoint: .leading, endPoint: .trailing))
            .overlay(alignment: .bottomLeading) {
                Capsule()
                    .fill(LinearGradient(colors: [accent, highlight], startPoint: .leading, endPoint: .trailing))
                    .frame(width: drawn ? 24 : 0, height: 2)
                    .offset(y: 4)
            }
            .onAppear {
                guard open else { return }
                if Motion.reduced { drawn = true } else { withAnimation(Calm.snap.delay(0.05)) { drawn = true } }
            }
    }
}
