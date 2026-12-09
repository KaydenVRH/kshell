import AppKit
import QuartzCore
import SwiftUI

/// The Solitude theme: slate, and one ember.
///
/// After the Omarchy theme of that name: a near-monochrome slate night —
/// grey text on near-black, hairlines in a cool stone grey — and a single
/// warm colour kept for the one thing that matters at a time: bone white,
/// like the paper of its wallpaper's ink drawing. (The code calls it the
/// ember, after the red it began as.)
/// Nothing glows, nothing drifts. Panels are square sheets with their big
/// corner folded back in a bevel, the ember lying along the fold. Motion is
/// the point: menus snap open out of an ember hairline in about a tenth of a
/// second, with a hard ease-out and no overshoot, and shut faster still.
/// Switching to the theme sends one ember line across each display, leaving
/// slate behind it.
///
/// The always-on pieces (frame, bar, focus border) are still: one ember
/// mark each, and hairlines.
public enum Solitude {
    public private(set) static var active = false
    /// The slate: cool stone grey, its hairlines and quiet surfaces (the
    /// theme's accent).
    static var slate = NSColor(red: 0.66, green: 0.68, blue: 0.69, alpha: 1)
    /// The ember: the one warm colour (the highlight) — bone white, like old
    /// paper, by default.
    static var ember = NSColor(red: 0.85, green: 0.80, blue: 0.69, alpha: 1)
    /// The ember's softer shade (the theme's `mid`).
    static var orange = NSColor(red: 0.75, green: 0.70, blue: 0.60, alpha: 1)
    /// The night behind it all (the theme's background, opaque).
    static var night = NSColor(red: 0.063, green: 0.075, blue: 0.082, alpha: 1)

    /// The slate sunk into the night: for lines that should barely be there.
    static var stone: NSColor { slate.blended(withFraction: 0.6, of: night) ?? slate }

    /// How big a resting panel's folded corner is (see `PanelStyle.fold`).
    static let panelFold: CGFloat = 14
    /// The ember mark's arms, on the frame and the focus border.
    static let markLength: CGFloat = 22
    /// The kit's motion: a hard ease-out, over before you notice it.
    static let snap = Animation.timingCurve(0.15, 1, 0.3, 1, duration: 0.12)

    public static func isSolitude(_ theme: Theme) -> Bool {
        theme.effects == "solitude" || theme.name?.lowercased() == "solitude"
    }

    /// Follow the theme; true when it has just been switched to.
    @discardableResult
    static func update(for theme: Theme) -> Bool {
        let was = active
        active = isSolitude(theme)
        if let colour = theme.accent?.nsColor { slate = colour }
        if let colour = theme.highlight?.nsColor { ember = colour }
        if let colour = theme.mid?.nsColor { orange = colour }
        if let colour = theme.background?.nsColor { night = colour.withAlphaComponent(1) }
        return active && !was
    }

    /// An ember corner mark: two arms of `arm` meeting round a corner of
    /// radius `radius` at `corner`, one running along x (toward the sign of
    /// `x`), the other along y (toward the sign of `y`).
    static func mark(at corner: CGPoint, x: CGFloat, y: CGFloat, radius: CGFloat, arm: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let r = max(0, radius)
        path.move(to: CGPoint(x: corner.x, y: corner.y + y * (r + arm)))
        path.addLine(to: CGPoint(x: corner.x, y: corner.y + y * r))
        if r > 0 {
            path.addArc(tangent1End: corner, tangent2End: CGPoint(x: corner.x + x * r, y: corner.y), radius: r)
        }
        path.addLine(to: CGPoint(x: corner.x + x * (r + arm), y: corner.y))
        return path
    }

    /// An ember stroke, glowing a little, its glow baked.
    static func emberLine(width: CGFloat = 1.5) -> CAShapeLayer {
        let line = CAShapeLayer()
        line.fillColor = nil
        line.strokeColor = ember.cgColor
        line.lineWidth = width
        line.lineCap = .square
        line.shadowColor = ember.cgColor
        line.shadowRadius = 3
        line.shadowOpacity = 0.55
        line.shadowOffset = .zero
        return line
    }
}

// MARK: - menus

/// Over a Solitude menu: a slate hairline round the outline, a little
/// brighter along the top, and the ember lying along the folded corner. As
/// the panel snaps open the ember strikes across the fold; closing, it goes
/// out with the rest.
final class SolitudeChromeView: NSView, ThemeChrome {
    private let rim = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    private let fold = Solitude.emberLine(width: 1.6)
    private var lastSize: CGSize = .zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false

        rim.colors = [Solitude.slate.withAlphaComponent(0.5).cgColor, Solitude.slate.withAlphaComponent(0.24).cgColor,
                      Solitude.slate.withAlphaComponent(0.16).cgColor]
        rim.locations = [0, 0.25, 1]
        rim.startPoint = CGPoint(x: 0.5, y: 1)
        rim.endPoint = CGPoint(x: 0.5, y: 0)
        rimMask.fillColor = nil
        rimMask.strokeColor = NSColor.black.cgColor
        rimMask.lineWidth = 1
        rim.mask = rimMask
        layer?.addSublayer(rim)

        fold.opacity = 0.9
        layer?.addSublayer(fold)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func fit(size: NSSize, style: PanelStyle?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let bounds = CGRect(origin: .zero, size: size)
        let inner = bounds.insetBy(dx: 0.5, dy: 0.5)
        let edge = style.map { PanelGeometry.path(in: inner, style: $0) }
            ?? CGPath(rect: inner, transform: nil)
        rim.frame = bounds
        rimMask.frame = bounds
        rimMask.path = edge
        fold.frame = bounds
        guard size != lastSize else { return }
        lastSize = size
        // the ember along the fold, set in from its ends
        if let style, let bevel = PanelGeometry.foldEdge(in: bounds.insetBy(dx: 1.5, dy: 1.5), style: style) {
            let path = CGMutablePath()
            path.addLines(between: [bevel.from, bevel.to])
            fold.path = path
        } else {
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: 1, y: size.height - 14), CGPoint(x: 1, y: size.height - 1),
                                    CGPoint(x: 14, y: size.height - 1)])
            fold.path = path
        }
        fold.shadowPath = fold.path?.copy(strokingWithWidth: 2, lineCap: .square, lineJoin: .miter, miterLimit: 4)
    }

    func powerOn() {
        fold.removeAllAnimations()
        fold.opacity = 0.9
        guard !Motion.reduced else { return }
        // struck across the fold as the panel lands, a flash, then settled
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.duration = 0.08
        draw.beginTime = CACurrentMediaTime() + 0.08
        draw.fillMode = .backwards
        draw.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1, 0.3, 1)
        fold.add(draw, forKey: "draw")
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.values = [1, 1, 0.9]
        flash.keyTimes = [0, 0.5, 1]
        flash.duration = 0.3
        flash.beginTime = CACurrentMediaTime() + 0.08
        fold.add(flash, forKey: "flash")
    }

    func powerOff() {
        fold.removeAllAnimations()
    }
}

// MARK: - the frame

/// Over the frame, per display: a slate hairline round the opening, and an
/// ember mark on its top leading corner — the one warm thing on the screen.
/// Nothing moves.
final class SolitudeFramePanel: FrameOverlayPanel {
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
        edge.strokeColor = Solitude.slate.withAlphaComponent(0.22).cgColor
        edge.lineWidth = 1
        root.layer?.addSublayer(edge)

        let mark = Solitude.emberLine(width: 1.5)
        mark.frame = bounds
        mark.path = Solitude.mark(at: CGPoint(x: opening.minX, y: opening.maxY), x: 1, y: -1,
                                  radius: radius, arm: Solitude.markLength)
        mark.bakeGlow(shape: mark.path, width: 1.5)
        root.layer?.addSublayer(mark)
    }
}

// MARK: - the bar

/// A slate hairline along the bar's foot, an ember dash at its leading end.
struct SolitudeBarTrim: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { SolitudeBarTrimView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class SolitudeBarTrimView: NSView {
    private let base = CAGradientLayer()
    private let dash = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        base.colors = [Solitude.slate.withAlphaComponent(0.3).cgColor, Solitude.slate.withAlphaComponent(0.22).cgColor,
                       Solitude.slate.withAlphaComponent(0).cgColor]
        base.locations = [0, 0.7, 1]
        base.startPoint = CGPoint(x: 0, y: 0.5)
        base.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(base)

        dash.backgroundColor = Solitude.ember.cgColor
        layer?.addSublayer(dash)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1)
        dash.frame = CGRect(x: 0, y: 0, width: min(28, bounds.width), height: 1.5)
        CATransaction.commit()
    }
}

// MARK: - switching in

/// Switching to Solitude: a veil of the night drops over each display and a
/// single ember line sweeps across it, leading edge to trailing, clearing
/// the veil behind it. Half a second, and done.
enum SolitudeSweep {
    private static var panels: [NSPanel] = []

    static func play() {
        guard panels.isEmpty, !Motion.reduced else { return }
        let duration = 0.42
        let start = 0.06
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
            let now = CACurrentMediaTime()
            let sweep = CAMediaTimingFunction(controlPoints: 0.7, 0, 0.25, 1)

            // the veil, cut away behind the line: its mask is pinned to the
            // trailing edge and narrows as the line crosses
            let veil = CALayer()
            veil.frame = bounds
            veil.backgroundColor = Solitude.night.withAlphaComponent(0.7).cgColor
            let cover = CALayer()
            cover.backgroundColor = NSColor.black.cgColor
            cover.anchorPoint = CGPoint(x: 1, y: 0.5)
            cover.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
            cover.position = CGPoint(x: bounds.maxX, y: bounds.midY)
            veil.mask = cover
            veil.opacity = 0
            root.layer?.addSublayer(veil)

            let line = CALayer()
            line.backgroundColor = Solitude.ember.cgColor
            line.bounds = CGRect(x: 0, y: 0, width: 2, height: bounds.height)
            line.position = CGPoint(x: bounds.minX, y: bounds.midY)
            line.shadowColor = Solitude.ember.cgColor
            line.shadowRadius = 10
            line.shadowOpacity = 0.9
            line.shadowOffset = .zero
            line.shadowPath = CGPath(rect: line.bounds, transform: nil)
            line.opacity = 0
            root.layer?.addSublayer(line)

            panel.contentView = root
            panel.orderFrontRegardless()

            func animate(_ layer: CALayer, _ key: String, _ values: [Any], _ times: [NSNumber], _ length: Double,
                         begin: Double, ease: CAMediaTimingFunction? = nil) {
                let a = CAKeyframeAnimation(keyPath: key)
                a.values = values
                a.keyTimes = times
                a.duration = length
                a.beginTime = now + begin
                a.fillMode = .both
                a.isRemovedOnCompletion = false
                if let ease { a.timingFunctions = Array(repeating: ease, count: max(1, values.count - 1)) }
                layer.add(a, forKey: key)
            }
            animate(veil, "opacity", [0, 1], [0, 1], start, begin: 0)
            animate(cover, "bounds.size.width", [bounds.width, 0], [0, 1], duration, begin: start, ease: sweep)
            animate(line, "position.x", [bounds.minX, bounds.maxX], [0, 1], duration, begin: start, ease: sweep)
            animate(line, "opacity", [0, 1, 1, 0], [0, 0.05, 0.85, 1], duration, begin: start)
            return panel
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + start + duration + 0.1) {
            for panel in panels { panel.orderOut(nil) }
            panels.removeAll()
        }
    }
}

// MARK: - SwiftUI pieces

/// A rectangle with its top leading corner folded back in one bevel.
struct FoldedRect: Shape {
    var fold: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        let f = min(fold, min(rect.width, rect.height) / 3)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + f, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + f))
        path.closeSubpath()
        return path
    }
}

/// Just the fold of a `FoldedRect`: the bevel, for the ember to lie along.
struct FoldLine: Shape {
    var fold: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        let f = min(fold, min(rect.width, rect.height) / 3)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + f))
        path.addLine(to: CGPoint(x: rect.minX + f, y: rect.minY))
        return path
    }
}

/// The ember block cursor: on, off, on — a hard blink, no fade.
struct EmberCursor: View {
    var colour = Color(nsColor: Solitude.ember)
    var width: CGFloat = 7
    var height: CGFloat = 14
    var live = true

    @State private var on = true

    var body: some View {
        Rectangle()
            .fill(colour)
            .frame(width: width, height: height)
            .opacity(on ? 1 : 0)
            .task(id: live) {
                on = true
                guard live, !Motion.reduced else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 530_000_000)
                    var hard = Transaction()
                    hard.disablesAnimations = true
                    withTransaction(hard) { on.toggle() }
                }
            }
            .allowsHitTesting(false)
    }
}

/// A slate hairline with an ember dash at its leading end.
struct SolitudeRule: View {
    let slate: Color
    var dash: CGFloat = 16

    var body: some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(slate.opacity(0.2)).frame(height: 1)
            Rectangle().fill(Color(nsColor: Solitude.ember)).frame(width: dash, height: 1.5)
        }
        .frame(height: 1.5)
    }
}

// MARK: - the kit

/// The header: the icon on a folded slate tile, the ember along its fold; the
/// title in plain lowercase; a hairline under it all, an ember dash at its
/// start.
struct SolitudeHeader<Trailing: View>: View {
    let icon: String
    let title: String
    var subtitle: String?
    let palette: KitPalette
    let trailing: Trailing

    @State private var arrived = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                FoldedRect(fold: 7)
                    .fill(palette.accent.opacity(0.07))
                    .overlay(FoldedRect(fold: 7).stroke(palette.accent.opacity(0.3), lineWidth: 1))
                    .overlay(FoldLine(fold: 7).stroke(Color(nsColor: Solitude.ember), lineWidth: 1.5))
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(palette.foreground)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(title.lowercased())
                    .font(.system(size: 15, weight: .medium))
                    .tracking(0.2)
                    .foregroundColor(palette.foreground)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5, design: .monospaced))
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
            SolitudeRule(slate: palette.accent)
                .padding(.horizontal, 16)
        }
        .offset(x: arrived ? 0 : -6)
        .opacity(arrived ? 1 : 0)
        .onAppear {
            guard !Motion.reduced else {
                arrived = true
                return
            }
            withAnimation(Solitude.snap.delay(0.04)) { arrived = true }
        }
    }
}

/// The armed row: a flat slate slab and an ember bar at its leading edge,
/// jumping row to row rather than gliding.
struct SolitudeCard: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let palette: KitPalette
    let highlight: Namespace.ID

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    Rectangle()
                        .fill(palette.accent.opacity(hovered ? 0.06 : 0))
                    if selected {
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(palette.accent.opacity(0.13))
                            Rectangle()
                                .fill(Color(nsColor: Solitude.ember))
                                .frame(width: 2)
                        }
                        .matchedGeometryEffect(id: "kit-armed", in: highlight)
                    }
                }
            }
            .animation(Solitude.snap, value: selected)
            .animation(.linear(duration: 0.06), value: hovered)
    }
}

/// The icon on a folded tile: slate outline at rest; live, a solid slate
/// tile with the ember along its fold.
struct SolitudeIconBubble: View {
    let symbol: String
    let active: Bool
    let palette: KitPalette
    let size: CGFloat

    var body: some View {
        ZStack {
            FoldedRect(fold: size * 0.2)
                .fill(active ? palette.accent.opacity(0.9) : palette.accent.opacity(0.06))
                .overlay(FoldedRect(fold: size * 0.2).stroke(palette.accent.opacity(active ? 0 : 0.28), lineWidth: 1))
            if active {
                FoldLine(fold: size * 0.2)
                    .stroke(Color(nsColor: Solitude.ember), lineWidth: 2)
            }
            Image(systemName: symbol)
                .font(.system(size: size * 0.34, weight: .regular))
                .foregroundColor(active ? Color(nsColor: Solitude.night) : palette.foreground.opacity(0.85))
        }
        .frame(width: size, height: size)
        .frame(width: size + 8, height: size + 8)
        .animation(Solitude.snap, value: active)
    }
}

/// The toggle: a square slot and a square block in it; on, the block is
/// ember and sits at the far end.
struct SolitudeToggle: View {
    let isOn: Bool
    let travelling: Bool
    let palette: KitPalette

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Rectangle()
                .fill(palette.accent.opacity(isOn ? 0.12 : 0.04))
                .overlay(Rectangle().stroke(palette.accent.opacity(isOn ? 0.45 : 0.25), lineWidth: 1))
            Rectangle()
                .fill(isOn ? Color(nsColor: Solitude.ember) : palette.accent.opacity(0.55))
                .frame(width: travelling ? 16 : 11, height: 11)
                .padding(.horizontal, 4)
        }
        .frame(width: 38, height: 19)
        .contentShape(Rectangle())
        .animation(Solitude.snap, value: isOn)
    }
}

/// A status word in lowercase mono, an ember square beside it while lit.
struct SolitudePill: View {
    let text: String
    let lit: Bool
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 5) {
            Rectangle()
                .fill(lit ? Color(nsColor: Solitude.ember) : palette.dim.opacity(0.5))
                .frame(width: 5, height: 5)
            Text(text.lowercased())
                .font(.system(size: 9.5, design: .monospaced))
        }
        .foregroundColor(lit ? palette.foreground : palette.dim)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Rectangle().stroke(palette.accent.opacity(lit ? 0.4 : 0.18), lineWidth: 1))
        .animation(Solitude.snap, value: lit)
    }
}

/// Keys in mono on flat slate, labels in quiet lowercase.
struct SolitudeHints: View {
    let hints: [(key: String, label: String)]
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                HStack(spacing: 5) {
                    Text(hint.key)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(palette.foreground)
                        .padding(.horizontal, 5)
                        .frame(minHeight: 17)
                        .background(Rectangle().fill(palette.accent.opacity(0.12)))
                    Text(hint.label.lowercased())
                        .font(.system(size: 10))
                        .foregroundColor(palette.dim)
                }
            }
        }
        .lineLimit(1)
    }
}

/// The empty state: a horizon, and on it one ember cursor, blinking.
struct SolitudeEmpty: View {
    let palette: KitPalette

    var body: some View {
        VStack(spacing: 0) {
            EmberCursor(width: 10, height: 20)
            Rectangle()
                .fill(LinearGradient(colors: [palette.accent.opacity(0), palette.accent.opacity(0.4), palette.accent.opacity(0)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 150, height: 1)
        }
        .frame(width: 150, height: 110)
    }
}
