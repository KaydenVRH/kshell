import AppKit
import SwiftUI

// MARK: - shapes

/// A row or tile with its four corners drawn out to tips, as an Astral panel's
/// are.
struct TipShape: InsettableShape {
    var flare: CGFloat = 3
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        // the outline is its own mirror image, so there's nothing to flip
        Path(PanelGeometry.path(in: rect.insetBy(dx: inset, dy: inset),
                                style: PanelStyle(radius: 0, filletRadius: 0, flare: flare)))
    }

    func inset(by amount: CGFloat) -> TipShape { TipShape(flare: flare, inset: inset + amount) }
}

/// A four-point star with hair-thin points.
struct SparkShape: Shape {
    var slim: CGFloat = 0.46

    func path(in rect: CGRect) -> Path {
        Path(Astral.spark(centre: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2, slim: slim))
    }
}

/// One thread of a skein.
struct StrandShape: Shape {
    var k: CGFloat
    var pinch: CGFloat = 0.5

    func path(in rect: CGRect) -> Path {
        Path(Astral.strand(k, size: rect.size, pinch: pinch)).offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// A star polygon in one long thread.
struct PolygramShape: Shape {
    var points = 7
    var step = 3

    func path(in rect: CGRect) -> Path {
        Path(Astral.polygram(points: points, step: step, radius: min(rect.width, rect.height) / 2,
                             centre: CGPoint(x: rect.midX, y: rect.midY)))
    }
}

/// The marks round an astrolabe.
struct TickShape: Shape {
    var count = 120

    func path(in rect: CGRect) -> Path {
        Path(Astral.ticks(count: count, radius: min(rect.width, rect.height) / 2,
                          centre: CGPoint(x: rect.midX, y: rect.midY)))
    }
}

/// The astrolabe, turning (in Core Animation, so it costs SwiftUI nothing).
struct Astrolabe: NSViewRepresentable {
    let ink: Color
    let spark: Color
    var period: Double = 40
    var orbits = false

    func makeNSView(context: Context) -> AstrolabeView {
        AstrolabeView(ink: NSColor(ink), spark: NSColor(spark), period: period, orbits: orbits)
    }

    func updateNSView(_ view: AstrolabeView, context: Context) {}
}

final class AstrolabeView: NSView {
    private let astrolabe: AstrolabeLayer
    private let period: Double

    init(ink: NSColor, spark: NSColor, period: Double, orbits: Bool) {
        astrolabe = AstrolabeLayer(ink: ink, spark: spark, orbits: orbits)
        self.period = period
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(astrolabe.layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        astrolabe.fit(radius: min(bounds.width, bounds.height) / 2)
        astrolabe.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
        if window != nil, bounds.width > 0 { astrolabe.turn(period: period) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { astrolabe.stop() } else { needsLayout = true }
    }
}

extension View {
    /// Kept in from an Astral panel's edges, which sit in from its tips.
    func clearOfFlare() -> some View {
        padding(Astral.active ? Astral.panelFlare * 0.7 : 0)
    }
}

// MARK: - lettering

/// Words that catch light letter by letter, the way stars come out: each one
/// flares white as it arrives and settles into the colour it has in the run
/// from `from` to `to`.
struct IgnitingText: View {
    let text: String
    let font: Font
    var tracking: CGFloat = 1.2
    let from: NSColor
    let to: NSColor
    var delay: Double = 0
    var per: Double = 0.022

    @State private var lit = false

    var body: some View {
        let letters = Array(text)
        HStack(spacing: 0) {
            ForEach(Array(letters.enumerated()), id: \.offset) { index, letter in
                let along = letters.count > 1 ? CGFloat(index) / CGFloat(letters.count - 1) : 0
                let animation = Animation.easeOut(duration: 0.34).delay(delay + Double(index) * per)
                Text(String(letter))
                    .font(font)
                    .tracking(tracking)
                    .foregroundColor(Color(nsColor: from.blended(withFraction: along, of: to) ?? from))
                    .overlay {
                        Text(String(letter)).font(font).tracking(tracking).foregroundColor(.white)
                            .opacity(lit ? 0 : 1)
                    }
                    .shadow(color: Color(nsColor: to).opacity(lit ? 0.35 : 0.9), radius: lit ? 4 : 9)
                    .opacity(lit ? 1 : 0)
                    .scaleEffect(lit ? 1 : 1.35)
                    .animation(Motion.reduced ? nil : animation, value: lit)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .onAppear { lit = true }
    }
}

/// A thread drawn between two stars.
struct ThreadRule: View {
    let accent: Color
    let highlight: Color
    var drawn: Bool

    var body: some View {
        HStack(spacing: 3) {
            SparkShape()
                .fill(Color(nsColor: Astral.white))
                .frame(width: 8, height: 8)
                .shadow(color: accent, radius: 3)
                .scaleEffect(drawn ? 1 : 0)
                .animation(Astral.snap, value: drawn)
            ZStack {
                ForEach(0..<3, id: \.self) { index in
                    StrandShape(k: CGFloat(index - 1), pinch: 0.42)
                        .trim(from: 0, to: drawn ? 1 : 0)
                        .stroke(LinearGradient(colors: [accent.opacity(0.9), highlight.opacity(0.75), highlight.opacity(0)],
                                               startPoint: .leading, endPoint: .trailing), lineWidth: 0.8)
                        .animation(Astral.drawn.delay(0.08 + Double(index) * 0.06), value: drawn)
                }
            }
        }
        .frame(height: 9)
    }
}

// MARK: - the kit

/// The header: the icon at the heart of a small astrolabe, the title catching
/// light letter by letter, and under it all a skein drawn out from a star.
struct AstralHeader<Trailing: View>: View {
    let icon: String
    let title: String
    var subtitle: String?
    let palette: KitPalette
    let trailing: Trailing

    @State private var arrived = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Astrolabe(ink: palette.accent, spark: palette.highlight, period: 36)
                    .frame(width: 58, height: 58)
                    .opacity(0.8)
                Circle()
                    .fill(RadialGradient(colors: [palette.accent.opacity(0.35), Color(nsColor: Astral.ground).opacity(0.7)],
                                         center: .center, startRadius: 0, endRadius: 15))
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Color(nsColor: Astral.white))
                    .shadow(color: palette.accent, radius: 5)
                    .symbolEffect(.bounce, value: arrived)
            }
            .frame(width: 46, height: 46)
            .scaleEffect(arrived ? 1 : 0.3)
            .rotationEffect(.degrees(arrived ? 0 : -90))
            .opacity(arrived ? 1 : 0)

            VStack(alignment: .leading, spacing: 3) {
                IgnitingText(text: title, font: .system(size: 15.5, weight: .medium), from: NSColor(palette.foreground),
                             to: NSColor(palette.accent), delay: 0.12)
                    .id(title)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(palette.foreground.opacity(0.6))
                        .lineLimit(1)
                        .rolls(subtitle)
                        .opacity(arrived ? 1 : 0)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.leading, 18)
        .padding(.trailing, 20)
        .padding(.top, 17)
        .padding(.bottom, 13)
        .overlay(alignment: .bottom) {
            ThreadRule(accent: palette.accent, highlight: palette.highlight, drawn: arrived)
                .padding(.horizontal, 20)
        }
        .onAppear {
            guard !Motion.reduced else {
                arrived = true
                return
            }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.72).delay(0.08)) { arrived = true }
        }
    }
}

/// The armed row: a sliver of nebula with its corners drawn out to tips,
/// gliding row to row, a star at its leading edge and light along its foot.
struct AstralCard: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let palette: KitPalette
    let highlight: Namespace.ID

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    TipShape(flare: 3)
                        .fill(palette.accent.opacity(hovered ? 0.08 : 0.025))
                    if selected {
                        ZStack {
                            TipShape(flare: 3)
                                .fill(LinearGradient(colors: [palette.accent.opacity(0.30),
                                                              Color(nsColor: Astral.violet).opacity(0.16),
                                                              palette.highlight.opacity(0.13)],
                                                     startPoint: .leading, endPoint: .trailing))
                            TipShape(flare: 3)
                                .stroke(LinearGradient(colors: [palette.accent.opacity(0.95), palette.accent.opacity(0.2),
                                                                palette.highlight.opacity(0.75)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                        }
                        .overlay(alignment: .bottom) {
                            Capsule()
                                .fill(LinearGradient(colors: [palette.accent.opacity(0), Color(nsColor: Astral.white),
                                                              palette.highlight.opacity(0)],
                                                     startPoint: .leading, endPoint: .trailing))
                                .frame(height: 1.2)
                                .padding(.horizontal, 26)
                                .padding(.bottom, 2)
                                .shadow(color: palette.accent, radius: 4)
                        }
                        .overlay(alignment: .leading) {
                            SparkShape()
                                .fill(Color(nsColor: Astral.white))
                                .frame(width: 15, height: 15)
                                .shadow(color: palette.accent, radius: 4)
                                .offset(x: -4.5)
                        }
                        .shadow(color: palette.accent.opacity(0.28), radius: 9)
                        .matchedGeometryEffect(id: "kit-armed", in: highlight)
                    }
                }
            }
            .animation(Astral.snap, value: selected)
            .animation(.kHover, value: hovered)
    }
}

/// The icon: a dark world with a planet riding a tilted orbit round it; live,
/// it's a star, lit, its four points out.
struct AstralIconBubble: View {
    let symbol: String
    let active: Bool
    let palette: KitPalette
    let size: CGFloat

    var body: some View {
        ZStack {
            SparkShape()
                .fill(LinearGradient(colors: [Color(nsColor: Astral.white), palette.accent], startPoint: .top,
                                     endPoint: .bottom))
                .frame(width: size * 1.42, height: size * 1.42)
                .scaleEffect(active ? 1 : 0.4)
                .rotationEffect(.degrees(active ? 0 : 45))
                .opacity(active ? 0.9 : 0)
            Circle()
                .fill(RadialGradient(colors: active
                    ? [palette.accent, Color(nsColor: Astral.violet), palette.highlight.opacity(0.9)]
                    : [Color(nsColor: Astral.violet).opacity(0.35), Color(nsColor: Astral.ground).opacity(0.8)],
                    center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.6))
                .overlay(Circle().stroke(LinearGradient(colors: [palette.accent.opacity(active ? 1 : 0.55),
                                                                 palette.highlight.opacity(active ? 0.9 : 0.25)],
                                                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                .frame(width: size * 0.88, height: size * 0.88)
                .shadow(color: palette.accent.opacity(active ? 0.7 : 0.15), radius: active ? 10 : 4)
            Circle()
                .fill(palette.highlight)
                .frame(width: 4, height: 4)
                .shadow(color: palette.highlight, radius: 2.5)
                .offset(x: size * 0.44)
                .rotationEffect(.degrees(active ? 315 : -42))
                .opacity(active ? 0 : 0.9)
            Image(systemName: symbol)
                .font(.system(size: size * 0.35, weight: .medium))
                .foregroundColor(active ? Color(nsColor: Astral.ground) : palette.foreground.opacity(0.9))
                .symbolEffect(.bounce, value: active)
        }
        .frame(width: size + 8, height: size + 8)
        .animation(.spring(response: 0.42, dampingFraction: 0.68), value: active)
    }
}

/// The toggle: a star on a thread. Off, a dim point at one end; on, it has slid
/// along to the other, the thread lit behind it, its points out.
struct AstralToggle: View {
    let isOn: Bool
    let travelling: Bool
    let palette: KitPalette

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? AnyShapeStyle(LinearGradient(colors: [Color(nsColor: Astral.violet).opacity(0.55),
                                                                   palette.accent.opacity(0.75)],
                                                          startPoint: .leading, endPoint: .trailing))
                           : AnyShapeStyle(Color(nsColor: Astral.ground).opacity(0.7)))
                .overlay(Capsule().stroke(LinearGradient(colors: [palette.accent.opacity(isOn ? 0.9 : 0.4),
                                                                  palette.highlight.opacity(isOn ? 0.9 : 0.2)],
                                                         startPoint: .leading, endPoint: .trailing), lineWidth: 0.9))
                .shadow(color: palette.accent.opacity(isOn ? 0.5 : 0), radius: 6)
            // the thread it rides
            Capsule()
                .fill(LinearGradient(colors: [palette.highlight.opacity(0.2), Color(nsColor: Astral.white)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: isOn ? 22 : 0, height: 1)
                .padding(.horizontal, 10)
                .opacity(isOn ? 1 : 0)
            ZStack {
                SparkShape()
                    .fill(Color(nsColor: Astral.white))
                    .frame(width: 25, height: 25)
                    .scaleEffect(isOn ? 1 : 0.2)
                    .rotationEffect(.degrees(isOn ? 0 : -90))
                    .shadow(color: palette.accent, radius: 4)
                Circle()
                    .fill(isOn ? Color(nsColor: Astral.white) : palette.foreground.opacity(0.55))
                    .frame(width: isOn ? 9 : 8, height: isOn ? 9 : 8)
            }
            .frame(width: 15, height: 15)
            // drawn out along the thread as it goes
            .scaleEffect(x: travelling ? 1.5 : 1, y: travelling ? 0.8 : 1)
            .padding(.horizontal, 4)
        }
        .frame(width: 42, height: 21)
        .contentShape(Capsule())
        .animation(Astral.snap, value: isOn)
        .animation(Astral.snap, value: travelling)
    }
}

/// A status word beside a star: a dim point, or lit with its points out.
struct AstralPill: View {
    let text: String
    let lit: Bool
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle().fill(palette.dim).frame(width: 4, height: 4).opacity(lit ? 0 : 1)
                DuskTwinkle(colour: palette.highlight, size: 10, period: 2.8, live: lit)
                    .scaleEffect(lit ? 1 : 0.1)
                    .opacity(lit ? 1 : 0)
                    .rotationEffect(.degrees(lit ? 0 : 90))
            }
            .frame(width: 10, height: 10)
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .tracking(0.3)
                .rolls(text)
        }
        .foregroundColor(lit ? palette.foreground : palette.dim)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(TipShape(flare: 1.8).fill(palette.accent.opacity(lit ? 0.18 : 0.06)))
        .overlay(TipShape(flare: 1.8).stroke(LinearGradient(colors: [palette.accent.opacity(lit ? 0.7 : 0.18),
                                                                     palette.highlight.opacity(lit ? 0.6 : 0.1)],
                                                            startPoint: .leading, endPoint: .trailing), lineWidth: 0.8))
        .animation(Astral.snap, value: lit)
    }
}

/// Keys on little tipped caps.
struct AstralHints: View {
    let hints: [(key: String, label: String)]
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 13) {
            ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                HStack(spacing: 6) {
                    Text(hint.key)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(palette.foreground.opacity(0.95))
                        .padding(.horizontal, 7)
                        .frame(minWidth: 22, minHeight: 19)
                        .background(TipShape(flare: 1.8).fill(palette.accent.opacity(0.12)))
                        .overlay(TipShape(flare: 1.8).stroke(palette.accent.opacity(0.5), lineWidth: 0.8))
                    Text(hint.label)
                        .font(.system(size: 11))
                        .foregroundColor(palette.dim)
                }
            }
        }
        .lineLimit(1)
    }
}

/// The empty state: the astrolabe with the guiding star in it, and a
/// constellation woven across it, star by star.
struct AstralEmpty: View {
    let palette: KitPalette

    @State private var drawn = false

    private static let stars = [CGPoint(x: 8, y: 74), CGPoint(x: 38, y: 40), CGPoint(x: 70, y: 58), CGPoint(x: 98, y: 22),
                                CGPoint(x: 126, y: 48), CGPoint(x: 152, y: 14)]

    var body: some View {
        ZStack {
            Astrolabe(ink: palette.accent, spark: palette.highlight, period: 60, orbits: true)
                .frame(width: 124, height: 124)
                .opacity(0.55)
            SparkShape()
                .fill(LinearGradient(colors: [Color(nsColor: Astral.white), palette.accent], startPoint: .top, endPoint: .bottom))
                .frame(width: 62, height: 62)
                .shadow(color: palette.accent, radius: 10)
                .scaleEffect(drawn ? 1 : 0.1)
                .animation(.spring(response: 0.6, dampingFraction: 0.6).delay(0.1), value: drawn)
            ZStack {
                Path { $0.addLines(Self.stars) }
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(LinearGradient(colors: [palette.accent, palette.highlight], startPoint: .leading,
                                           endPoint: .trailing), lineWidth: 0.9)
                    .animation(.easeInOut(duration: 1).delay(0.3), value: drawn)
                ForEach(Array(Self.stars.enumerated()), id: \.offset) { index, point in
                    SparkShape()
                        .fill(Color(nsColor: Astral.white))
                        .frame(width: index % 2 == 0 ? 9 : 13, height: index % 2 == 0 ? 9 : 13)
                        .shadow(color: index % 3 == 1 ? palette.highlight : palette.accent, radius: 4)
                        .scaleEffect(drawn ? 1 : 0)
                        .position(point)
                        .animation(.spring(response: 0.35, dampingFraction: 0.55).delay(0.3 + Double(index) * 0.17), value: drawn)
                }
            }
            .frame(width: 160, height: 90)
            .offset(y: 2)
        }
        .frame(width: 170, height: 126)
        .onAppear { drawn = true }
    }
}

/// The theme picker's lettering: it catches light letter by letter, over a
/// thread drawn between two stars while it's armed.
struct AstralName: View {
    let name: String
    let accent: Color
    let highlight: Color
    let foreground: Color
    let open: Bool

    @State private var drawn = false

    var body: some View {
        IgnitingText(text: name, font: .system(size: 14.5, weight: .medium), tracking: 1.6,
                     from: NSColor(foreground), to: NSColor(open ? highlight : accent), per: open ? 0.03 : 0)
            .overlay(alignment: .bottomLeading) {
                ThreadRule(accent: accent, highlight: highlight, drawn: drawn)
                    .frame(width: 92)
                    .offset(x: -3, y: 9)
                    .opacity(open ? 1 : 0)
            }
            .onAppear { if open { drawn = true } }
    }
}

/// The play button: the guiding star's ring, its points out and the
/// astrolabe turning round it while music plays.
struct AstralPlayFace: View {
    let tint: Color
    let playing: Bool
    let hovering: Bool

    var body: some View {
        ZStack {
            if playing {
                Astrolabe(ink: tint, spark: Color(nsColor: Astral.rose), period: 24)
                    .frame(width: 92, height: 92)
                    .opacity(0.75)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            SparkShape()
                .fill(LinearGradient(colors: [Color(nsColor: Astral.white), tint], startPoint: .top, endPoint: .bottom))
                .frame(width: 96, height: 96)
                .scaleEffect(playing ? 1 : 0.62)
                .opacity(playing ? 0.85 : 0.4)
            Circle()
                .fill(RadialGradient(colors: [Color(nsColor: Astral.violet), Color(nsColor: Astral.ground)],
                                     center: UnitPoint(x: 0.35, y: 0.25), startRadius: 0, endRadius: 46))
                .overlay(Circle().stroke(LinearGradient(colors: [tint, Color(nsColor: Astral.rose)], startPoint: .topLeading,
                                                        endPoint: .bottomTrailing), lineWidth: 1.3))
                .frame(width: 52, height: 52)
                .shadow(color: tint.opacity(hovering ? 1 : 0.6), radius: hovering ? 16 : 10)
        }
        .frame(width: 56, height: 56)
        .animation(.spring(response: 0.5, dampingFraction: 0.65), value: playing)
        .animation(Astral.snap, value: hovering)
    }
}

// MARK: - the weaving

/// Switching to Astral weaves it across every display: the screen sinks into
/// deep sky and the stars come out; threads of light are drawn in from both
/// sides and pinch together in the middle, where the guiding star catches;
/// the astrolabe is drawn round it in one turn while the nebula blooms
/// behind; then the star pulses, a ring of light goes out through all of it,
/// and what's left is the desktop, changed.
enum AstralWeave {
    private static var panels: [NSPanel] = []
    static let duration: Double = 4.4

    static func play() {
        guard panels.isEmpty, !Motion.reduced else { return }
        panels = NSScreen.screens.map { screen in
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.level = WindowLevel.overlay
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            let host = NSHostingView(rootView: AstralWeaveView(size: screen.frame.size))
            host.frame = NSRect(origin: .zero, size: screen.frame.size)
            panel.contentView = host
            panel.orderFrontRegardless()
            return panel
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            for panel in panels { panel.orderOut(nil) }
            panels.removeAll()
        }
    }
}

struct AstralWeaveView: View {
    let size: CGSize
    /// Seconds in, for a still of it; nil plays it.
    var still: Double?

    @State private var dark = false
    @State private var threads = false
    @State private var caught = false
    @State private var drawn = false
    @State private var pulse = false
    @State private var gone = false

    private let star = Color(nsColor: Astral.star)
    private let rose = Color(nsColor: Astral.rose)
    private let teal = Color(nsColor: Astral.teal)
    private let white = Color(nsColor: Astral.white)
    private var round: CGFloat { min(size.width, size.height) * 0.46 }

    var body: some View {
        ZStack {
            Color(nsColor: Astral.ground).opacity(gone ? 0 : dark ? 0.82 : 0)
            // the nebula, blooming out from behind the star
            ZStack {
                cloud(star, 1.5, CGSize(width: -0.10, height: -0.05), 0.34)
                cloud(rose, 1.2, CGSize(width: 0.22, height: -0.12), 0.26)
                cloud(teal, 0.9, CGSize(width: -0.24, height: 0.16), 0.20)
                cloud(Color(nsColor: Astral.violet), 1.3, CGSize(width: 0.12, height: 0.20), 0.36)
            }
            .scaleEffect(gone ? 1.5 : drawn ? 1 : 0.2)
            .opacity(gone ? 0 : drawn ? 1 : 0)
            .blendMode(.screen)
            Twinkles(colours: [white, star, rose], count: 54)
                .opacity(gone ? 0 : dark ? 1 : 0)

            // the threads, drawn in from both sides at once
            ZStack {
                ForEach(0..<13, id: \.self) { index in
                    let k = CGFloat(index - 6) / 6
                    ForEach([true, false], id: \.self) { leading in
                        StrandShape(k: k)
                            .trim(from: leading ? 0 : (threads ? 0.5 : 1), to: leading ? (threads ? 0.5 : 0) : 1)
                            .stroke(Color(nsColor: Astral.thread(-k)).opacity(index % 2 == 0 ? 0.8 : 0.45),
                                    lineWidth: index % 3 == 0 ? 1.3 : 0.8)
                            .animation(.timingCurve(0.45, 0, 0.2, 1, duration: 1.1).delay(Double((index * 5) % 13) * 0.03),
                                       value: threads)
                    }
                }
            }
            .frame(width: size.width, height: size.height * 0.62)
            .shadow(color: star.opacity(0.5), radius: 5)
            .scaleEffect(y: gone ? 0.02 : 1)
            .opacity(gone ? 0 : 1)

            astrolabe
                .scaleEffect(gone ? 1.35 : 1)
                .opacity(gone ? 0 : 1)

            // the ring of light, going out
            Circle()
                .stroke(LinearGradient(colors: [white, rose], startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: pulse ? 1 : 6)
                .frame(width: round * 0.4, height: round * 0.4)
                .shadow(color: star, radius: 12)
                .scaleEffect(pulse ? 9 : 0.2)
                .opacity(pulse ? 0 : caught ? 1 : 0)

            // the guiding star, and the light it throws across the lens
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [white, star.opacity(0.5), .clear], center: .center, startRadius: 0,
                                         endRadius: round * 0.28))
                    .frame(width: round * 0.56, height: round * 0.56)
                SparkShape(slim: 0.26)
                    .fill(white)
                    .frame(width: round * 1.7, height: round * 1.7)
                SparkShape(slim: 0.34)
                    .fill(star)
                    .frame(width: round * 0.6, height: round * 0.6)
                    .rotationEffect(.degrees(45))
                Capsule()
                    .fill(LinearGradient(colors: [.clear, star.opacity(0.7), white, rose.opacity(0.7), .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: size.width, height: 1.6)
                    .scaleEffect(x: pulse ? 1 : 0.35)
            }
            .blendMode(.screen)
            .scaleEffect(gone ? 0.05 : pulse ? 1.25 : caught ? 0.8 : 0.02)
            .opacity(gone ? 0 : caught ? 1 : 0)
        }
        .frame(width: size.width, height: size.height)
        .ignoresSafeArea()
        .onAppear(perform: run)
    }

    private var astrolabe: some View {
        ZStack {
            Circle().trim(from: 0, to: drawn ? 1 : 0)
                .stroke(star, lineWidth: 1.4)
                .shadow(color: star, radius: 7)
                .rotationEffect(.degrees(drawn ? 0 : -160))
            Circle().trim(from: 0, to: drawn ? 1 : 0)
                .stroke(star.opacity(0.5), lineWidth: 0.8)
                .padding(round * 0.025)
                .rotationEffect(.degrees(drawn ? 0 : 160))
            TickShape().trim(from: 0, to: drawn ? 1 : 0)
                .stroke(white.opacity(0.7), lineWidth: 1)
                .padding(round * 0.025)
                .rotationEffect(.degrees(drawn ? 20 : -60))
            PolygramShape().trim(from: 0, to: drawn ? 1 : 0)
                .stroke(LinearGradient(colors: [star, rose], startPoint: .top, endPoint: .bottom).opacity(0.7), lineWidth: 1)
                .padding(round * 0.1)
                .rotationEffect(.degrees(drawn ? -14 : 40))
            ForEach(0..<12, id: \.self) { index in
                SparkShape()
                    .fill(index % 3 == 0 ? rose : white)
                    .frame(width: index % 3 == 0 ? 30 : 14, height: index % 3 == 0 ? 30 : 14)
                    .shadow(color: index % 3 == 0 ? rose : star, radius: 6)
                    .scaleEffect(drawn ? 1 : 0)
                    .offset(y: -round / 2)
                    .rotationEffect(.degrees(Double(index) * 30))
                    .animation(.spring(response: 0.4, dampingFraction: 0.5).delay(0.1 + Double(index) * 0.07), value: drawn)
            }
            ForEach(0..<3, id: \.self) { index in
                Ellipse().trim(from: 0, to: drawn ? 1 : 0)
                    .stroke([rose, teal, star][index].opacity(0.75), lineWidth: 1)
                    .frame(width: round * [1.62, 1.3, 1.45][index], height: round * [0.44, 0.52, 0.30][index])
                    .rotationEffect(.degrees([26, 86, -34][index] + (drawn ? 0 : -50)))
            }
        }
        .frame(width: round, height: round)
    }

    private func cloud(_ colour: Color, _ scale: CGFloat, _ at: CGSize, _ alpha: Double) -> some View {
        let side = max(size.width, size.height) * 0.75 * scale
        return Circle()
            .fill(RadialGradient(colors: [colour.opacity(alpha), colour.opacity(alpha * 0.4), .clear], center: .center,
                                 startRadius: 0, endRadius: side / 2))
            .frame(width: side, height: side)
            .offset(x: size.width * at.width, y: size.height * at.height)
    }

    private func at(_ time: Double, _ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + time, execute: action)
    }

    private func run() {
        if let still {
            dark = true
            threads = still > 0.3
            caught = still > 1.2
            drawn = still > 1.4
            return
        }
        withAnimation(.easeOut(duration: 0.7)) { dark = true }
        at(0.2) { threads = true }
        at(1.25) { withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { caught = true } }
        at(1.4) { withAnimation(.timingCurve(0.3, 0, 0.1, 1, duration: 1.3)) { drawn = true } }
        at(2.9) { withAnimation(.timingCurve(0.1, 0.6, 0.3, 1, duration: 1.2)) { pulse = true } }
        at(3.35) { withAnimation(.easeInOut(duration: 0.95)) { gone = true } }
    }
}
