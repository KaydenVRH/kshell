import AppKit
import SwiftUI

// MARK: - the styles that draw their own glass

/// The bar in one of the styles shaped to its widgets (`BarStyle.drawsOwnGlass`):
/// the window is a clear strip and everything in it is drawn here.
struct ShapedBar: View {
    @ObservedObject var viewModel: BarViewModel
    let notchWidth: CGFloat
    let style: BarStyle
    let pill: Namespace.ID
    let display: String
    let originX: CGFloat
    let shapesChanged: () -> Void

    private var appearance: BarConfig { viewModel.appearance }
    /// Drops labels while the halves don't fit.
    @StateObject private var fit = BarFit()

    var body: some View {
        GeometryReader { geo in
            Group {
                switch style {
                case .split: split(geo.size)
                case .pills: pills(geo.size)
                case .notch: NotchWings(viewModel: viewModel, notchWidth: notchWidth, pill: pill,
                                        size: geo.size, display: display, originX: originX,
                                        shapesChanged: shapesChanged)
                case .dock: dock(geo.size)
                default: bare(geo.size)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // MARK: split

    /// Two halves of glass, the notch (or a narrow gap) between them.
    private func split(_ size: CGSize) -> some View {
        let gap: CGFloat = 10
        return HStack(spacing: 0) {
            half(viewModel.left, key: "left", alignment: .leading)
            if notchWidth > 0 {
                Color.clear.frame(width: notchWidth + gap * 2)
            } else if viewModel.center.isEmpty {
                Color.clear.frame(width: gap * 1.4)
            } else {
                Color.clear.frame(width: gap)
                region(viewModel.center)
                    .padding(.horizontal, appearance.paddingX)
                    .frame(maxHeight: .infinity)
                    .background(BarGlass(radius: 11, appearance: appearance, theme: viewModel.theme))
                    .reportsShape(shapesChanged)
                Color.clear.frame(width: gap)
            }
            half(viewModel.right, key: "right", alignment: .trailing)
                .calloutsOpen(.leading)
        }
    }

    private func half(_ runtimes: [WidgetRuntime], key: String, alignment: Alignment) -> some View {
        let pool = BarFit.Pool(name: key, keys: [key], runtimes: runtimes)
        // exactly its half, whatever's on it: the widgets lie over it
        return Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .fittingRoom(fit, pool: pool)
            .overlay(alignment: alignment) {
                BarRegion(runtimes: runtimes, viewModel: viewModel, pill: pill,
                          collapsed: fit.collapsed, shortened: fit.shortened, onHover: fit.hover)
                    .fixedSize()
                    .fitting(fit, key: key, pool: pool)
            }
            .clipped()
            .padding(.horizontal, appearance.paddingX)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .clipped()
            .background(BarGlass(radius: 11, appearance: appearance, theme: viewModel.theme))
            .reportsShape(shapesChanged)
    }

    // MARK: pills

    /// Each widget (or run of alike ones) on its own capsule of glass, beside
    /// the notch rather than under it.
    private func pills(_ size: CGSize) -> some View {
        let left = Self.groups(viewModel.left)
        let right = Self.groups(viewModel.right)
        let gap: CGFloat = 6
        return Group {
            if notchWidth > 0 {
                let half = max((size.width - notchWidth) / 2 - gap, 0)
                HStack(spacing: 0) {
                    pillRun(left, gap: gap).frame(width: half, alignment: .leading).clipped()
                    Color.clear.frame(width: notchWidth + gap * 2)
                    pillRun(right, gap: gap).calloutsOpen(.leading).frame(width: half, alignment: .trailing).clipped()
                }
            } else {
                HStack(spacing: 0) {
                    pillRun(left, gap: gap)
                    Spacer(minLength: 0)
                    pillRun(Self.groups(viewModel.center), gap: gap)
                    Spacer(minLength: 0)
                    pillRun(right, gap: gap).calloutsOpen(.leading)
                }
            }
        }
    }

    private func pillRun(_ groups: [[WidgetRuntime]], gap: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                BarPill(gap: gap, appearance: appearance, theme: viewModel.theme, shapesChanged: shapesChanged) {
                    region(group)
                }
            }
        }
        .padding(.horizontal, -gap / 2)
    }

    /// Widgets that belong on one pill: the workspaces (with the Apple menu
    /// before them), a run of the little switches, and the status icons as
    /// one tray. Chevrons and spacers
    /// go: the gaps between pills say what they said.
    static func groups(_ runtimes: [WidgetRuntime]) -> [[WidgetRuntime]] {
        let switches = AddOns.all.reduce(into: Set(["caffeine", "keep_awake", "animations", "motion"])) {
            $0.formUnion($1.switchWidgets)
        }
        let tray: Set<String> = ["volume", "battery", "cpu", "ram", "wifi", "bluetooth"]
        func kind(_ runtime: WidgetRuntime) -> String {
            let type = runtime.model.spec.type
            if type == "apple" || type == "workspaces" { return "workspaces" }
            if tray.contains(type) { return "tray" }
            return switches.contains(type) ? "switches" : type
        }
        var groups: [[WidgetRuntime]] = []
        var last: String?
        for runtime in runtimes {
            let type = runtime.model.spec.type
            if type == "chevron" || type == "spacer" { last = nil; continue }
            let k = kind(runtime)
            if ["workspaces", "switches", "tray"].contains(k), k == last, !groups.isEmpty {
                groups[groups.count - 1].append(runtime)
            } else {
                groups.append([runtime])
            }
            last = k
        }
        return groups
    }

    // MARK: dock

    /// Everything on one rounded bar, centred along the bottom and only as
    /// wide as what's on it.
    private func dock(_ size: CGSize) -> some View {
        let runs = [viewModel.left, viewModel.center, viewModel.right].filter { !$0.isEmpty }
        return HStack(spacing: 0) {
            ForEach(Array(runs.enumerated()), id: \.offset) { i, run in
                if i > 0 {
                    Circle()
                        .fill((viewModel.theme.accent?.color ?? .white).opacity(0.55))
                        .frame(width: 4, height: 4)
                        .padding(.horizontal, 9)
                }
                region(run).calloutsOpen(i > 0 && i == runs.count - 1 ? .leading : .trailing)
            }
        }
        .padding(.horizontal, appearance.paddingX + 4)
        .frame(maxHeight: .infinity)
        .background(BarGlass(radius: 16, appearance: appearance, theme: viewModel.theme))
        // its outline, for panels to rise out of
        .background(AnchorProbe(keys: ["dock"]))
        .reportsShape(shapesChanged)
        .frame(maxWidth: size.width)
        .frame(width: size.width, height: size.height)
        .animation(.kLayout, value: viewModel.left.count + viewModel.right.count)
    }

    // MARK: bare

    /// No glass: the widgets over a shade that fades out downward, enough to
    /// read them over any wallpaper.
    private func bare(_ size: CGSize) -> some View {
        let top = appearance.edge == .top
        return BarRegions(viewModel: viewModel, notchWidth: notchWidth, pill: pill,
                          totalWidth: size.width - appearance.paddingX * 2)
            .padding(.horizontal, appearance.paddingX)
            .shadow(color: .black.opacity(0.75), radius: 2.5, y: 1)
            .shadow(color: .black.opacity(0.35), radius: 8)
            .frame(width: size.width, height: size.height)
            .background(
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.42), location: 0),
                    .init(color: .black.opacity(0.16), location: 0.6),
                    .init(color: .clear, location: 1),
                ], startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top)
            )
    }

    private func region(_ runtimes: [WidgetRuntime]) -> some View {
        BarRegion(runtimes: runtimes, viewModel: viewModel, pill: pill, compact: style.compact)
    }
}

/// One run of widgets.
struct BarRegion: View {
    let runtimes: [WidgetRuntime]
    @ObservedObject var viewModel: BarViewModel
    let pill: Namespace.ID
    var compact = false
    /// From the bar's `BarFit`, as values, so the run redraws when they change.
    var collapsed: Set<ObjectIdentifier> = []
    var shortened: Set<ObjectIdentifier> = []
    var onHover: ((WidgetModel, Bool) -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(runtimes.enumerated()), id: \.offset) { _, runtime in
                WidgetItemView(model: runtime.model, appearance: viewModel.appearance,
                               theme: viewModel.theme, pill: pill, compact: compact,
                               collapsed: collapsed.contains(ObjectIdentifier(runtime.model)),
                               shortened: shortened.contains(ObjectIdentifier(runtime.model)),
                               onHover: onHover.map { hover in { [model = runtime.model] in hover(model, $0) } })
            }
        }
    }
}

/// The left, centre and right runs across the bar, kept either side of the
/// notch when there is one.
struct BarRegions: View {
    @ObservedObject var viewModel: BarViewModel
    let notchWidth: CGFloat
    let pill: Namespace.ID
    let totalWidth: CGFloat

    var body: some View {
        if notchWidth > 0 {
            let available = max(totalWidth, 0)
            let half = max((available - notchWidth) / 2, 0)
            HStack(spacing: 0) {
                BarRegion(runtimes: viewModel.left, viewModel: viewModel, pill: pill)
                    .frame(width: half, alignment: .leading)
                    .clipped()
                Color.clear.frame(width: notchWidth)
                BarRegion(runtimes: viewModel.right, viewModel: viewModel, pill: pill)
                    .calloutsOpen(.leading)
                    .frame(width: half, alignment: .trailing)
                    .clipped()
            }
        } else {
            HStack(spacing: 0) {
                BarRegion(runtimes: viewModel.left, viewModel: viewModel, pill: pill)
                Spacer(minLength: 0)
                BarRegion(runtimes: viewModel.center, viewModel: viewModel, pill: pill)
                Spacer(minLength: 0)
                BarRegion(runtimes: viewModel.right, viewModel: viewModel, pill: pill)
                    .calloutsOpen(.leading)
            }
        }
    }
}

// MARK: - a pill

/// A capsule of glass round some widgets, there only while one of them is:
/// a pill whose widgets have all hidden takes no room at all.
struct BarPill<Content: View>: View {
    let gap: CGFloat
    let appearance: BarConfig
    let theme: Theme
    let shapesChanged: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var filled = false

    var body: some View {
        content()
            .onGeometryChange(for: Bool.self) { $0.size.width > 1 } action: { filled = $0 }
            .padding(.horizontal, filled ? 7 : 0)
            .frame(maxHeight: .infinity)
            .padding(.vertical, 2)
            .background {
                if filled {
                    BarGlass(radius: .infinity, appearance: appearance, theme: theme)
                        .padding(.vertical, 2)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .reportsShape(shapesChanged)
            .padding(.horizontal, filled ? gap / 2 : 0)
            .animation(.kLayout, value: filled)
    }
}

// MARK: - the notch's wings

/// Notch: the bar grown out of the notch, as black as it is, a wing either
/// side holding the widgets — only as long as they need, so the wings grow
/// and shrink with what's on them. Concave shoulders where they meet the
/// screen's edge, like the notch's own.
struct NotchWings: View {
    @ObservedObject var viewModel: BarViewModel
    let notchWidth: CGFloat
    let pill: Namespace.ID
    let size: CGSize
    let display: String
    let originX: CGFloat
    let shapesChanged: () -> Void
    @State private var leftWidth: CGFloat = 0
    /// The wings taking the knock of a panel folding back up into them: 0 at
    /// rest, 1 squashed up and spread at the ends.
    @State private var give: CGFloat = 0
    @State private var rightWidth: CGFloat = 0

    /// Room between the widgets and the wing's ends.
    static let outer: CGFloat = 16
    static let inner: CGFloat = 12

    var body: some View {
        let core = notchWidth > 0 ? notchWidth : 20
        let half = max((size.width - core) / 2, 0)
        let (left, right) = wings(half: half, core: core)
        // a panel folding back up into them knocks the wings up a little and
        // spreads them at the ends, the way a thing squashes when it's hit
        // (never so short the notch itself would show below them)
        let height = size.height - 3 - 3.2 * give
        let squeeze = -7 * give
        let accent = viewModel.theme.accent?.color ?? .white
        ZStack(alignment: .topLeading) {
            WingsShape(from: half - left + squeeze, to: half + core + right - squeeze, fillet: 9, radius: 13, height: height)
                .fill(Color.black)
            WingsShape(from: half - left + squeeze, to: half + core + right - squeeze, fillet: 9, radius: 13, height: height)
                .stroke(
                    LinearGradient(colors: [accent.opacity(0), accent.opacity(0.55), accent.opacity(0)],
                                   startPoint: .leading, endPoint: .trailing),
                    lineWidth: 1
                )
                .mask(LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom))
                .leavesOpenings(band: 7)
            HStack(spacing: 0) {
                BarRegion(runtimes: viewModel.left, viewModel: viewModel, pill: pill, compact: true)
                    .fixedSize()
                    .calloutsOpen(.leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { leftWidth = $0 }
                    .padding(.trailing, Self.inner)
                    .frame(width: half, alignment: .trailing)
                    .clipped()
                Color.clear.frame(width: core)
                BarRegion(runtimes: viewModel.right, viewModel: viewModel, pill: pill, compact: true)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rightWidth = $0 }
                    .padding(.leading, Self.inner)
                    .frame(width: half, alignment: .leading)
                    .clipped()
            }
            .frame(height: height)
            .environment(\.barCalloutFill, .black)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .animation(.spring(response: 0.5, dampingFraction: 0.78), value: left)
        .animation(.spring(response: 0.5, dampingFraction: 0.78), value: right)
        .onChange(of: left + right) { shapesChanged() }
        .onChange(of: viewModel.absorbed[display] ?? 0) {
            // the hit: sharp
            withAnimation(.easeOut(duration: 0.06)) { give = 1 }
            // the recovery: firm, one small swing past and home
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.62)) { give = 0 }
            }
        }
    }
}

extension NotchWings {
    /// How far each wing reaches out from the notch: as far as its widgets
    /// need, or further to meet whatever is hanging from them.
    func wings(half: CGFloat, core: CGFloat) -> (CGFloat, CGFloat) {
        var left = min(leftWidth > 0 ? leftWidth + Self.outer + Self.inner : 0, half)
        var right = min(rightWidth > 0 ? rightWidth + Self.outer + Self.inner : 0, half)
        if let reach = viewModel.wingReach[display] {
            left = min(max(left, half - (reach.lowerBound - originX)), half)
            right = min(max(right, reach.upperBound - originX - half - core), half)
        }
        return (left, right)
    }
}

/// The wings' outline, from `from` to `to` across, hanging `height` from the
/// top edge.
struct WingsShape: Shape {
    var from: CGFloat
    var to: CGFloat
    let fillet: CGFloat
    let radius: CGFloat
    var height: CGFloat

    // the ends spread and draw in, and the wings give as a panel folds back
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(from, to), height) }
        set { from = newValue.first.first; to = newValue.first.second; height = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard to - from > radius * 2 else { return p }
        let f = fillet, r = min(radius, height / 2), h = height
        p.move(to: CGPoint(x: from - f, y: 0))
        p.addQuadCurve(to: CGPoint(x: from, y: f), control: CGPoint(x: from, y: 0))
        p.addLine(to: CGPoint(x: from, y: h - r))
        p.addQuadCurve(to: CGPoint(x: from + r, y: h), control: CGPoint(x: from, y: h))
        p.addLine(to: CGPoint(x: to - r, y: h))
        p.addQuadCurve(to: CGPoint(x: to, y: h - r), control: CGPoint(x: to, y: h))
        p.addLine(to: CGPoint(x: to, y: f))
        p.addQuadCurve(to: CGPoint(x: to + f, y: 0), control: CGPoint(x: to, y: 0))
        p.closeSubpath()
        return p
    }
}

// MARK: - glass

/// A piece of the bar's glass: the desktop frosted behind it, the bar's tint
/// over that and a hairline round it catching the light from above.
struct BarGlass: View {
    /// Corner radius; `.infinity` for a capsule.
    let radius: CGFloat
    let appearance: BarConfig
    let theme: Theme

    var body: some View {
        GeometryReader { geo in
            let r = min(radius, geo.size.height / 2)
            let shape = RoundedRectangle(cornerRadius: r, style: .circular)
            let accent = theme.accent?.color ?? .white
            ZStack {
                if appearance.blur { FrostedGlass(radius: r) }
                shape.fill(appearance.background.color)
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.2), accent.opacity(0.16), .white.opacity(0.05)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
                .leavesOpenings(band: 3)
            }
        }
    }
}

/// The desktop frosted through the bar's window, rounded at `radius`.
struct FrostedGlass: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask(radius)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        if view.maskImage?.capInsets.top != radius { view.maskImage = Self.mask(radius) }
    }

    /// A stretchable rounded rectangle: the window server cuts the blur to it.
    static func mask(_ radius: CGFloat) -> NSImage {
        let r = max(0, radius)
        let edge = r * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        return image
    }
}

extension View {
    /// Tell the bar's window when this shape moves or resizes, so the shadow
    /// it casts follows.
    func reportsShape(_ changed: @escaping () -> Void) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { _ in changed() }
    }
}
