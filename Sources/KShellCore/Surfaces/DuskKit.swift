import AppKit
import SwiftUI

// MARK: - shapes

/// A crescent: the lit limb toward the trailing side and up.
struct CrescentShape: Shape {
    var thickness: CGFloat = 0.34

    func path(in rect: CGRect) -> Path {
        // SwiftUI's y runs down: draw flipped so it lies the same way as the
        // layers' moon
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
            .shadow(color: colour.opacity(0.9), radius: size * 0.45)
            .opacity(dim ? 0.3 : 1)
            .scaleEffect(dim ? 0.7 : 1)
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
            Circle()
                .fill(RadialGradient(colors: [(palette?.highlight ?? Color(nsColor: Dusk.glow)).opacity(0.25), .clear],
                                     center: .center, startRadius: size * 0.3, endRadius: size * 1.2))
                .frame(width: size * 2.4, height: size * 2.4)
            Circle().fill((palette?.accent ?? Color(nsColor: Dusk.accent)).opacity(0.18))
                .frame(width: size, height: size)
            CrescentShape()
                .fill(Color(nsColor: Dusk.moon))
                .shadow(color: (palette?.highlight ?? Color(nsColor: Dusk.glow)).opacity(0.8), radius: size * 0.3)
                .frame(width: size, height: size)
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
            .shadow(color: palette.highlight.opacity(0.6), radius: 3)
    }
}

/// A few faint stars scattered over a tile, always in the same places.
struct DuskSpeckle: View {
    var count = 5
    var seed: UInt64 = 7
    var colour: Color = Color(nsColor: Dusk.moon)

    var body: some View {
        GeometryReader { geo in
            let stars = Dusk.starField(count: count, seed: seed, band: false)
            ForEach(Array(stars.enumerated()), id: \.offset) { _, star in
                Circle()
                    .fill(colour.opacity(Double(star.alpha)))
                    .frame(width: star.size * 1.1, height: star.size * 1.1)
                    .position(x: star.point.x * geo.size.width, y: (1 - star.point.y) * geo.size.height)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The evening as a fill: lavender at the top through rose into the
/// afterglow at the foot.
func duskSky(_ palette: KitPalette, _ alpha: (top: Double, mid: Double, foot: Double)) -> LinearGradient {
    LinearGradient(colors: [palette.accent.opacity(alpha.top), Color(nsColor: Dusk.rose).opacity(alpha.mid),
                            palette.highlight.opacity(alpha.foot)],
                   startPoint: .top, endPoint: .bottom)
}

/// Deep space as a fill: indigo, plum where the nebula is.
func duskSpace(_ palette: KitPalette) -> RadialGradient {
    RadialGradient(colors: [Color(nsColor: Dusk.plum).opacity(0.9), Color(nsColor: Dusk.indigo),
                            Color(nsColor: Dusk.ground)],
                   center: UnitPoint(x: 0.3, y: 0.25), startRadius: 0, endRadius: 40)
}

// MARK: - the kit

/// The header: the icon on a tile of deep space, specked with stars and lit
/// along its rim from the sunset side, a star twinkling on its corner; the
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
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(duskSpace(palette))
                    .overlay(DuskSpeckle(count: 6, seed: 11).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(LinearGradient(colors: [palette.accent.opacity(0.7), Color(nsColor: Dusk.rose).opacity(0.4),
                                                        palette.highlight.opacity(0.8)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                    .shadow(color: palette.accent.opacity(0.35), radius: 6)
                    .overlay {
                        Image(systemName: icon)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(LinearGradient(colors: [Color(nsColor: Dusk.moon), palette.accent],
                                                            startPoint: .top, endPoint: .bottom))
                            .shadow(color: palette.accent.opacity(0.7), radius: 4)
                    }
                DuskTwinkle(size: 8, period: 3.2)
                    .offset(x: 4, y: -4)
                    .opacity(arrived ? 1 : 0)
                    .scaleEffect(arrived ? 1 : 0.2)
            }
            .frame(width: 34, height: 34)
            .scaleEffect(arrived ? 1 : 0.6)
            .rotationEffect(.degrees(arrived ? 0 : -12))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: [palette.foreground, palette.foreground, palette.accent],
                                                    startPoint: .leading, endPoint: .trailing))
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
        .padding(.top, 15)
        .padding(.bottom, 11)
        .overlay(alignment: .bottom) {
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(LinearGradient(colors: [palette.accent.opacity(0.25), palette.foreground.opacity(0.06),
                                                  palette.foreground.opacity(0.02)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(height: 1)
                HStack(spacing: 4) {
                    DuskDash(palette: palette, width: arrived ? 36 : 0)
                    DuskStarShape()
                        .fill(palette.highlight)
                        .frame(width: 6, height: 6)
                        .shadow(color: palette.highlight, radius: 3)
                        .opacity(arrived ? 1 : 0)
                }
            }
            .frame(height: 6)
            .padding(.horizontal, 16)
        }
        .offset(y: arrived ? 0 : 6)
        .opacity(arrived ? 1 : 0)
        .onAppear {
            guard !Motion.reduced else {
                arrived = true
                return
            }
            withAnimation(Dusk.snap.delay(0.12)) { arrived = true }
        }
    }
}

/// The armed row: a pill of evening sky — lavender warming toward the
/// afterglow, a few stars in it — gliding row to row, the sun's light along
/// its foot and a star at its leading edge.
struct DuskCard: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let palette: KitPalette
    let highlight: Namespace.ID

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(palette.accent.opacity(hovered ? 0.07 : 0))
                    if selected {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(LinearGradient(colors: [palette.accent.opacity(0.28),
                                                          Color(nsColor: Dusk.rose).opacity(0.12),
                                                          palette.highlight.opacity(0.1)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .overlay(DuskSpeckle(count: 7, seed: 23)
                                .opacity(0.6)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous)))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(LinearGradient(colors: [palette.accent.opacity(0.5),
                                                                Color(nsColor: Dusk.rose).opacity(0.25),
                                                                palette.highlight.opacity(0.4)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.9))
                            .overlay(alignment: .bottom) {
                                Capsule()
                                    .fill(LinearGradient(colors: [palette.accent.opacity(0),
                                                                  palette.accent.opacity(0.9), Color(nsColor: Dusk.moon),
                                                                  palette.highlight, palette.highlight.opacity(0)],
                                                         startPoint: .leading, endPoint: .trailing))
                                    .frame(height: 1.3)
                                    .padding(.horizontal, 12)
                                    .shadow(color: palette.highlight.opacity(0.9), radius: 4)
                            }
                            .overlay(alignment: .leading) {
                                DuskTwinkle(size: 10, period: 2.2)
                                    .offset(x: -5)
                            }
                            .shadow(color: palette.accent.opacity(0.25), radius: 8)
                            .matchedGeometryEffect(id: "kit-armed", in: highlight)
                    }
                }
            }
            .animation(Dusk.snap, value: selected)
            .animation(.easeOut(duration: 0.1), value: hovered)
    }
}

/// The icon on a tile: quiet at rest, deep space; live, a tile of the
/// evening sky with a star or two out and a glow off it.
struct DuskIconBubble: View {
    let symbol: String
    let active: Bool
    let palette: KitPalette
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(active ? AnyShapeStyle(duskSky(palette, (1, 0.9, 1)))
                             : AnyShapeStyle(duskSpace(palette)))
                .overlay(DuskSpeckle(count: active ? 3 : 5, seed: 41, colour: active ? .white : Color(nsColor: Dusk.moon))
                    .opacity(active ? 0.7 : 0.5)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)))
                .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .stroke(LinearGradient(colors: [palette.accent.opacity(active ? 0 : 0.45), palette.highlight.opacity(active ? 0 : 0.3)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                .shadow(color: (active ? palette.highlight : palette.accent).opacity(active ? 0.5 : 0.15), radius: active ? 9 : 4)
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundColor(active ? Color(nsColor: Dusk.ground) : palette.foreground.opacity(0.9))
        }
        .frame(width: size, height: size)
        .scaleEffect(active ? 1 : 0.95)
        .frame(width: size + 8, height: size + 8)
        .animation(Dusk.snap, value: active)
    }
}

/// The toggle: a capsule of night sky, lit with the evening while on, a few
/// stars coming out in it; its knob a moon — a thin crescent while off, full
/// and glowing while on.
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
                      : AnyShapeStyle(Color(nsColor: Dusk.indigo)))
                .overlay(Capsule().stroke(palette.accent.opacity(isOn ? 0 : 0.35), lineWidth: 0.8))
                .overlay(alignment: .leading) {
                    HStack(spacing: 4) {
                        DuskStarShape().fill(Color.white).frame(width: 4, height: 4)
                        DuskStarShape().fill(Color.white.opacity(0.7)).frame(width: 3, height: 3).offset(y: -3)
                    }
                    .padding(.leading, 6)
                    .opacity(isOn ? 0.9 : 0)
                    .scaleEffect(isOn ? 1 : 0.3)
                }
                .shadow(color: palette.highlight.opacity(isOn ? 0.45 : 0), radius: 6)
            ZStack {
                Circle()
                    .fill(isOn ? Color(nsColor: Dusk.moon) : palette.foreground.opacity(0.12))
                    .shadow(color: Color(nsColor: Dusk.moon).opacity(isOn ? 0.9 : 0), radius: 5)
                CrescentShape(thickness: 0.4)
                    .fill(palette.foreground.opacity(0.85))
                    .opacity(isOn ? 0 : 1)
                    .rotationEffect(.degrees(isOn ? 90 : 0))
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
                DuskTwinkle(colour: palette.highlight, size: 9, period: 2.4, live: lit)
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
        .background(Capsule().fill(lit ? AnyShapeStyle(LinearGradient(colors: [palette.accent.opacity(0.24),
                                                                                palette.highlight.opacity(0.14)],
                                                                       startPoint: .leading, endPoint: .trailing))
                                       : AnyShapeStyle(palette.foreground.opacity(0.06))))
        .overlay(Capsule().stroke(palette.accent.opacity(lit ? 0.35 : 0), lineWidth: 0.7))
        .animation(Dusk.snap, value: lit)
    }
}

/// Keys on soft caps of night sky, labels quiet beside them.
struct DuskHints: View {
    let hints: [(key: String, label: String)]
    let palette: KitPalette

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                HStack(spacing: 5) {
                    Text(hint.key)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundColor(palette.foreground.opacity(0.92))
                        .padding(.horizontal, 6)
                        .frame(minWidth: 20, minHeight: 19)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color(nsColor: Dusk.indigo).opacity(0.8))
                                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(LinearGradient(colors: [palette.accent.opacity(0.45),
                                                                    palette.highlight.opacity(0.3)],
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

/// The empty state: a ringed planet lit from the sunset side, the crescent
/// moon beyond it and a constellation drawn faintly behind.
struct DuskEmpty: View {
    let palette: KitPalette

    @State private var turned = false

    var body: some View {
        ZStack {
            // a constellation, faint
            Path { path in
                let points = [CGPoint(x: 12, y: 30), CGPoint(x: 36, y: 12), CGPoint(x: 60, y: 26), CGPoint(x: 86, y: 8),
                              CGPoint(x: 112, y: 22)]
                path.addLines(points)
            }
            .stroke(palette.accent.opacity(0.28), style: StrokeStyle(lineWidth: 0.8, dash: [2.5, 2.5]))
            .frame(width: 124, height: 40)
            .offset(x: -10, y: -42)
            // the far half of the ring
            Ellipse().trim(from: 0.5, to: 1)
                .stroke(LinearGradient(colors: [palette.accent.opacity(0.3), palette.highlight.opacity(0.6)],
                                       startPoint: .leading, endPoint: .trailing), lineWidth: 1.6)
                .frame(width: 118, height: 30)
                .rotationEffect(.degrees(-14))
            Circle()
                .fill(RadialGradient(colors: [Color(nsColor: Dusk.plum), Color(nsColor: Dusk.indigo), Color(nsColor: Dusk.ground)],
                                     center: UnitPoint(x: 0.72, y: 0.28), startRadius: 0, endRadius: 46))
                .overlay(Circle().stroke(LinearGradient(colors: [palette.highlight, Color(nsColor: Dusk.rose),
                                                                 palette.accent.opacity(0.2)],
                                                        startPoint: .topTrailing, endPoint: .bottomLeading), lineWidth: 1.6))
                .shadow(color: palette.accent.opacity(0.4), radius: 14)
                .frame(width: 60, height: 60)
            Ellipse().trim(from: 0, to: 0.5)
                .stroke(LinearGradient(colors: [palette.accent.opacity(0.65), palette.highlight.opacity(0.95)],
                                       startPoint: .leading, endPoint: .trailing), lineWidth: 1.6)
                .frame(width: 118, height: 30)
                .rotationEffect(.degrees(-14))
            DuskMoon(size: 18, palette: palette).offset(x: 56, y: -34)
            DuskTwinkle(size: 9, period: 2.8).offset(x: -54, y: -18)
            DuskTwinkle(colour: palette.highlight, size: 6, period: 3.6).offset(x: -28, y: 40)
            DuskTwinkle(colour: palette.accent, size: 6, period: 2.2).offset(x: 62, y: 24)
        }
        .frame(width: 150, height: 120)
        .rotationEffect(.degrees(turned ? 0 : -6))
        .onAppear {
            guard !Motion.reduced else {
                turned = true
                return
            }
            withAnimation(Dusk.rise) { turned = true }
        }
    }
}

/// The theme picker's lettering: the name warming from starlight through
/// lavender into peach beside a crescent, the evening's colours drawn under
/// it and a star coming out at their end while it's armed.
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
                .tracking(open ? 1.2 : 0.4)
                .foregroundStyle(LinearGradient(colors: open ? [Color(nsColor: Dusk.moon), accent, highlight]
                                                             : [foreground, foreground],
                                                startPoint: .leading, endPoint: .trailing))
                .shadow(color: accent.opacity(open ? 0.6 : 0), radius: 5)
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
                    .frame(width: drawn ? 34 : 0, height: 2)
                DuskStarShape()
                    .fill(highlight)
                    .frame(width: 6, height: 6)
                    .opacity(drawn ? 1 : 0)
            }
            .offset(y: 5)
        }
        .animation(Dusk.snap, value: open)
        .onAppear {
            guard open else { return }
            if Motion.reduced { drawn = true } else { withAnimation(Dusk.snap.delay(0.05)) { drawn = true } }
        }
    }
}
