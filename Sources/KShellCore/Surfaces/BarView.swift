import SwiftUI

/// The SwiftUI content of a bar: left / center / right runs of widgets over a
/// themed background. One view per display, all sharing the same view model.
///
/// When the display has a notch, the bar still spans it (background goes all
/// the way across), but the left and right widget runs are clamped to the two
/// areas beside the notch so nothing renders behind it.
public struct BarView: View {
    @ObservedObject var viewModel: BarViewModel
    let notchWidth: CGFloat
    /// How this bar is cut. Fixed for the window's life: a bar in another
    /// style is another window.
    let style: BarStyle
    /// Called as the drawn shapes move, so the window's shadow can follow.
    let shapesChanged: () -> Void
    /// Which display it's on, and where its left end is on screen: for the
    /// notch's wings to meet what hangs from them.
    let display: String
    let originX: CGFloat
    /// The focus pill moves between items through this.
    @Namespace private var pill
    /// Drops labels while the widgets don't fit.
    @StateObject private var fit = BarFit()

    public init(viewModel: BarViewModel, notchWidth: CGFloat = 0, style: BarStyle? = nil,
                display: String = "", originX: CGFloat = 0, shapesChanged: @escaping () -> Void = {}) {
        self.viewModel = viewModel
        self.notchWidth = notchWidth
        self.style = style ?? viewModel.appearance.style
        self.display = display
        self.originX = originX
        self.shapesChanged = shapesChanged
    }

    public var body: some View {
        Group {
            if style.drawsOwnGlass {
                ShapedBar(viewModel: viewModel, notchWidth: notchWidth, style: style, pill: pill,
                          display: display, originX: originX, shapesChanged: shapesChanged)
            } else {
                classic
            }
        }
        .environment(\.barOpenings, BarOpenings(ranges: viewModel.openings[display] ?? [], originX: originX,
                                                atBottom: viewModel.appearance.edge == .top))
        .stillWhenReduced()
    }

    /// Strip, plate and float: one piece of glass, cut by the window.
    @ViewBuilder
    private var classic: some View {
        let edge = viewModel.appearance.edge
        let plate = BarPlate.style(viewModel, edge: edge)
        let inset = plate.map { BarPlate.insets(edge: edge, style: $0) } ?? (0, 0, 0)
        GeometryReader { geometry in
            content(totalWidth: geometry.size.width - inset.side * 2)
                .padding(.horizontal, viewModel.appearance.paddingX + inset.side)
                .padding(.top, inset.top)
                .padding(.bottom, inset.bottom)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .background {
                    viewModel.appearance.background.color
                    // Dusk: a strip of night sky behind the widgets.
                    if Dusk.isDusk(viewModel.theme) {
                        DuskBarSky(style: plate, edge: edge)
                            .allowsHitTesting(false)
                    }
                }
                .overlay {
                    // Cut as a panel: the theme's menu chrome on the plate.
                    if let plate, BarChrome.dresses(viewModel.theme) {
                        BarChrome(style: plate, edge: edge, theme: viewModel.theme)
                            .allowsHitTesting(false)
                            .leavesOpenings()
                    }
                }
                .overlay(alignment: .bottom) {
                    trims(plate: plate)
                        .leavesOpenings()
                }
                // on a plate, the trims run along its foot, not the strip's
                .padding(.horizontal, plate == nil ? 0 : BarPlate.gap)
                .overlay {
                    // Float: a hairline round it, catching the light from above.
                    if style == .float {
                        let accent = viewModel.theme.accent?.color ?? .white
                        RoundedRectangle(cornerRadius: viewModel.appearance.cornerRadius, style: .circular)
                            .strokeBorder(
                                LinearGradient(colors: [.white.opacity(0.24), accent.opacity(0.22), .white.opacity(0.06)],
                                               startPoint: .top, endPoint: .bottom),
                                lineWidth: 1
                            )
                            .allowsHitTesting(false)
                            .leavesOpenings()
                    }
                }
        }
    }

    /// The theme's trim along the bar's foot.
    @ViewBuilder
    private func trims(plate: PanelStyle?) -> some View {
                    // Stark: a ruled, glowing baseline with a light sweeping it.
                    if plate != nil, BarChrome.dresses(viewModel.theme) {
                        // (the chrome above takes the trim's place)
                    } else if Hud.isHud(viewModel.theme) {
                        HudBarTrim()
                            .frame(height: 6)
                            .allowsHitTesting(false)
                    } else if Neon.isNeon(viewModel.theme) {
                        // Neon: a tube along the bar's foot with a glint running it.
                        NeonBarTrim()
                            .frame(height: 4)
                            .allowsHitTesting(false)
                    } else if Arcane.isArcane(viewModel.theme) {
                        // Arcane: sparkles winking along the bar's foot.
                        ArcaneBarTrim()
                            .frame(height: viewModel.appearance.height)
                            .allowsHitTesting(false)
                    } else if Eclipse.isEclipse(viewModel.theme) {
                        // Eclipse: a moonlit hairline with a star gliding along it.
                        EclipseBarTrim()
                            .frame(height: 2)
                            .allowsHitTesting(false)
                    } else if Abyss.isAbyss(viewModel.theme) {
                        // Abyss: a glow line, a pulse along it, bubbles rising.
                        AbyssBarTrim()
                            .frame(height: viewModel.appearance.height)
                            .allowsHitTesting(false)
                    } else if Forge.isForge(viewModel.theme) {
                        // Forge: a seam of hot metal, a pour along it, embers.
                        ForgeBarTrim()
                            .frame(height: viewModel.appearance.height)
                            .allowsHitTesting(false)
                    } else if Frost.isFrost(viewModel.theme) {
                        // Frost: rime along the foot, a glint, glitter rising.
                        FrostBarTrim()
                            .frame(height: viewModel.appearance.height)
                            .allowsHitTesting(false)
                    } else if Phosphor.isPhosphor(viewModel.theme) {
                        // Phosphor: a glowing baseline, a refresh sweep, a cursor.
                        PhosphorBarTrim()
                            .frame(height: 4)
                            .allowsHitTesting(false)
                    } else if Sakura.isSakura(viewModel.theme) {
                        // Sakura: a gold hairline with blossoms, petals dropping.
                        SakuraBarTrim()
                            .frame(height: viewModel.appearance.height)
                            .allowsHitTesting(false)
                    } else if Tempest.isTempest(viewModel.theme) {
                        // Tempest: current along the foot, surging.
                        TempestBarTrim()
                            .frame(height: 10)
                            .allowsHitTesting(false)
                    } else if Obsidian.isObsidian(viewModel.theme) {
                        // Obsidian: a glass hairline, a glint streaking along it.
                        ObsidianBarTrim()
                            .frame(height: 3)
                            .allowsHitTesting(false)
                    } else if Solitude.isSolitude(viewModel.theme) {
                        // Solitude: a slate hairline, an ember dash at its start.
                        SolitudeBarTrim()
                            .frame(height: 2)
                            .allowsHitTesting(false)
                    } else if Dusk.isDusk(viewModel.theme) {
                        // Dusk: lavender through rose into the afterglow, a
                        // meteor falling along it now and then.
                        DuskBarTrim(inset: plate.map { PanelGeometry.spikeLength($0) } ?? 0)
                            .frame(height: 4)
                            .allowsHitTesting(false)
                    } else if Astral.isAstral(viewModel.theme) {
                        // Astral: a skein of three threads woven along the
                        // foot, a bead of light sliding through it.
                        AstralBarTrim()
                            .frame(height: 8)
                            .allowsHitTesting(false)
                    } else if Calm.isCalm(viewModel.theme) {
                        // Paper, Moss: the accent running into the glow,
                        // a soft light gliding along it now and then.
                        CalmBarTrim()
                            .frame(height: 4)
                            .allowsHitTesting(false)
                    }
    }

    @ViewBuilder
    private func content(totalWidth: CGFloat) -> some View {
        if notchWidth > 0 {
            let available = max(totalWidth - viewModel.appearance.paddingX * 2, 0)
            let half = max((available - notchWidth) / 2, 0)
            let left = BarFit.Pool(name: "left", keys: ["left"], runtimes: viewModel.left)
            let right = BarFit.Pool(name: "right", keys: ["right"], runtimes: viewModel.right)
            HStack(spacing: 0) {
                region(viewModel.left)
                    .fixedSize()
                    .fitting(fit, key: "left", pool: left)
                    .frame(width: half, alignment: .leading)
                    .fittingRoom(fit, pool: left)
                    .clipped()
                Color.clear.frame(width: notchWidth)
                region(viewModel.right)
                    .fixedSize()
                    .calloutsOpen(.leading)
                    .fitting(fit, key: "right", pool: right)
                    .frame(width: half, alignment: .trailing)
                    .fittingRoom(fit, pool: right)
                    .clipped()
            }
        } else {
            let all = BarFit.Pool(name: "all", keys: ["left", "center", "right"],
                                  runtimes: viewModel.left + viewModel.center + viewModel.right)
            HStack(spacing: 0) {
                region(viewModel.left).fixedSize().fitting(fit, key: "left", pool: all)
                Spacer(minLength: 0)
                region(viewModel.center).fixedSize().fitting(fit, key: "center", pool: all)
                Spacer(minLength: 0)
                region(viewModel.right).fixedSize().calloutsOpen(.leading).fitting(fit, key: "right", pool: all)
            }
            .frame(maxWidth: .infinity)
            .fittingRoom(fit, pool: all)
        }
    }

    @ViewBuilder
    private func region(_ runtimes: [WidgetRuntime]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(runtimes.enumerated()), id: \.offset) { _, runtime in
                WidgetItemView(
                    model: runtime.model,
                    appearance: viewModel.appearance,
                    theme: viewModel.theme,
                    pill: pill,
                    collapsed: fit.isCollapsed(runtime.model),
                    shortened: fit.isShortened(runtime.model),
                    onHover: { [fit, model = runtime.model] inside in fit.hover(model, inside) }
                )
            }
        }
    }
}

struct WidgetItemView: View {
    @ObservedObject var model: WidgetModel
    let appearance: BarConfig
    let theme: Theme
    let pill: Namespace.ID
    /// Icons only for the status widgets, their labels sliding out under the
    /// pointer: the styles that are only as long as what's on them.
    var compact = false
    /// Its label dropped while the bar is short of room (`BarFit`); it
    /// slides out under the pointer.
    var collapsed = false
    /// Its label cut short while the bar is short of room.
    var shortened = false
    var onHover: ((Bool) -> Void)?

    @State private var hovered = false

    private var iconSize: Double {
        appearance.iconFontSize ?? appearance.fontSize + 3
    }

    var body: some View {
        if !model.hidden && !model.switchedOff {
            if model.flexible {
                Spacer(minLength: 0)
            } else {
                HStack(spacing: model.spacing) {
                    if duskMoon {
                        // Dusk: tonight's moon, in its phase, for the clock
                        DuskMoonPhase(size: iconSize * 0.78)
                            .padding(.horizontal, 2)
                    } else if let icon = model.icon, !icon.isEmpty {
                        // one icon giving way to another (the volume muted,
                        // the battery on charge) shrinks out under it
                        ZStack {
                            NerdIcon(
                                symbol: icon,
                                fontName: iconFontName,
                                size: iconSize,
                                color: iconColor,
                                slack: model.spacing
                            )
                            .id(icon)
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                        }
                        .layoutPriority(1)
                    }
                    if model.name == NowPlayingWidget.name, !model.label.isEmpty, !collapsed {
                        // the song, or (alt-p) the line of it being sung
                        NowPlayingLabel(song: shownLabel,
                                        font: .custom(appearance.fontFamily, size: appearance.fontSize),
                                        colour: labelColor, accent: theme.accent?.color ?? .accentColor,
                                        width: compact ? 200 : 250)
                    } else if !model.label.isEmpty && inlineLabel {
                        Text(shownLabel)
                            .font(.custom(appearance.fontFamily, size: appearance.fontSize))
                            .foregroundColor(labelColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .minimumScaleFactor(0.9)
                            .contentTransition(.numericText())
                            .transition(.scale(scale: 0.7, anchor: .leading).combined(with: .opacity))
                            .background {
                                // Neon: hovered, the label splits into its
                                // colour fringes, like a mistracked tape.
                                if neonHover {
                                    ZStack {
                                        label.foregroundColor(Color(nsColor: Neon.cyan).opacity(0.8)).offset(x: -1.6)
                                        label.foregroundColor(Color(nsColor: Neon.magenta).opacity(0.8)).offset(x: 1.6)
                                    }
                                }
                            }
                    }
                }
                .padding(.horizontal, model.paddingX)
                .padding(.horizontal, model.active ? (Hud.isHud(theme) || Neon.isNeon(theme) ? 7 : 4) : 0)
                .background {
                    if model.active {
                        if Neon.isNeon(theme) {
                            // Neon: a slanted tag, outlined in the other tube colour.
                            SlantShape(slant: 5)
                                .fill(labelColor.opacity(0.22))
                                .overlay(SlantShape(slant: 5).stroke(labelColor, lineWidth: 1.2).offset(x: 1, y: -0.5))
                                .shadow(color: labelColor.opacity(0.8), radius: 4)
                                .padding(.vertical, 5)
                                .modifier(NeonStrikeUp())
                                .matchedGeometryEffect(id: "active", in: pill)
                        } else if Dusk.isDusk(theme) {
                            // Dusk: a ringed planet, a moon on its ring.
                            DuskPlanet(colour: labelColor)
                                .matchedGeometryEffect(id: "active", in: pill)
                        } else if Astral.isAstral(theme) {
                            // Astral: the guiding star's mark, a ring with
                            // four points through it.
                            AstralMark(colour: labelColor)
                                .matchedGeometryEffect(id: "active", in: pill)
                        } else if Hud.isHud(theme) {
                            // Stark: a targeting bracket instead of a pill.
                            ZStack {
                                ChamferShape(cut: 4).fill(labelColor.opacity(0.14))
                                BracketShape(arm: 5)
                                    .stroke(labelColor, lineWidth: 1.5)
                                    .shadow(color: labelColor.opacity(0.9), radius: 3)
                            }
                            .padding(.vertical, 5)
                            .matchedGeometryEffect(id: "active", in: pill)
                        } else {
                            Capsule()
                                .fill(labelColor.opacity(0.2))
                                .overlay(Capsule().stroke(labelColor.opacity(0.35), lineWidth: 1))
                                .padding(.vertical, 5)
                                .matchedGeometryEffect(id: "active", in: pill)
                        }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    // Dusk: a star comes out over whatever is under the pointer
                    if hovered && Astral.isAstral(theme) && model.action != nil {
                        SparkShape()
                            .fill(Color(nsColor: Astral.white))
                            .frame(width: 12, height: 12)
                            .shadow(color: Color(nsColor: Astral.star), radius: 3)
                            .offset(x: 2, y: 2)
                            .transition(.scale(scale: 0.1).combined(with: .opacity))
                            .allowsHitTesting(false)
                    }
                    if hovered && Dusk.isDusk(theme) && model.action != nil {
                        DuskStarShape()
                            .fill(Color(nsColor: Dusk.moon))
                            .frame(width: 6, height: 6)
                            .shadow(color: Color(nsColor: Dusk.glow), radius: 3)
                            .offset(x: 1, y: 3)
                            .transition(.scale(scale: 0.1).combined(with: .opacity))
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                // where it is, for a panel to unfold out of it
                .background(AnchorProbe(keys: anchorKeys))
                .scaleEffect(pressed ? 0.86 : hovered && callout == nil && model.action != nil ? 1.08 : 1)
                .offset(x: jolt)
                .onHover { inside in
                    hovered = inside
                    onHover?(inside)
                    if inside && Neon.isNeon(theme) { glitch() }
                    if inside {
                        BarScroll.target = model
                    } else if BarScroll.target === model {
                        BarScroll.target = nil
                    }
                }
                .animation(.kHover, value: hovered)
                .onTapGesture { press() }
                // the label it can't show in full, over its neighbours: they
                // never move, so the pointer stays on what it's on
                .overlay { if let callout { calloutView(callout) } }
                .animation(.easeOut(duration: 0.14), value: callout)
                .zIndex(callout == nil ? 0 : 1)
                .onAppear { if BarPreview.hovering.map({ $0 == model.spec.type || $0 == model.name }) == true { hovered = true } }
                .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
    }

    /// Under a click: the widget dips, and springs back as it lets go.
    @State private var pressed = false

    private func press() {
        guard let action = model.action else { return }
        withAnimation(.easeOut(duration: 0.07)) { pressed = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.kBouncy) { pressed = false }
        }
        action()
    }

    private var neonHover: Bool { hovered && Neon.isNeon(theme) }

    /// Which way a hovered widget's label opens, and what it's drawn on.
    @Environment(\.barCalloutEdge) private var calloutEdge
    @Environment(\.barCalloutFill) private var calloutFill

    /// Whether the label shows in the bar. Never because of the pointer: a
    /// label sliding out in place pushed the widgets beside it along, out
    /// from under the pointer, and the next one under it did the same —
    /// the bar jittered from one to the next.
    private var inlineLabel: Bool { (!compact || keepsLabel) && !collapsed }

    /// What shows over the neighbours under the pointer: the label, when the
    /// bar has only the icon or a cut-down label; for the lyrics, the song.
    private var callout: String? {
        guard hovered, !model.label.isEmpty else { return nil }
        let full = model.label.count > 90 ? String(model.label.prefix(89)) + "…" : model.label
        if model.name == NowPlayingWidget.name, inlineLabel,
           NowPlayingWidget.shared.mode == .lyrics, BarLyrics.shared.current != nil {
            return full
        }
        if !inlineLabel { return full }
        return shownLabel == model.label ? nil : full
    }

    /// The widget again, whole, on a piece of the bar over its neighbours:
    /// its icon where it was, the label out the open side.
    private func calloutView(_ text: String) -> some View {
        let opensLeft = calloutEdge == .leading
        // an icon alone keeps its place; a label being finished keeps reading on
        let iconFirst = !opensLeft || inlineLabel
        let accent = theme.accent?.color ?? .white
        let bg = appearance.background
        let fill = calloutFill ?? Color(.sRGB, red: bg.r, green: bg.g, blue: bg.b, opacity: 1)
        let words = Text(text)
            .font(.custom(appearance.fontFamily, size: appearance.fontSize))
            .foregroundColor(labelColor)
            .lineLimit(1)
            .fixedSize()
        return GeometryReader { geo in
            HStack(spacing: model.spacing) {
                if !iconFirst { words }
                if duskMoon {
                    DuskMoonPhase(size: iconSize * 0.78).padding(.horizontal, 2)
                } else if let icon = model.icon, !icon.isEmpty {
                    NerdIcon(symbol: icon, fontName: iconFontName, size: iconSize,
                             color: iconColor, slack: model.spacing)
                }
                if iconFirst { words }
            }
            .padding(.horizontal, model.paddingX)
            .padding(.horizontal, model.active ? (Hud.isHud(theme) || Neon.isNeon(theme) ? 7 : 4) : 0)
            .frame(minWidth: geo.size.width, minHeight: geo.size.height, alignment: iconFirst ? .leading : .trailing)
            // its own size, however little room the widget has
            .fixedSize()
            .background {
                Capsule().fill(fill)
                    .overlay(Capsule().strokeBorder(accent.opacity(0.4), lineWidth: 1))
                    .shadow(color: .black.opacity(0.4), radius: 5)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: opensLeft ? .trailing : .leading)
        }
        .allowsHitTesting(false)
        .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: opensLeft ? .trailing : .leading)))
    }

    /// What a panel can name this widget by: its type, and its name if it has one.
    private var anchorKeys: [String] {
        [model.spec.type] + (model.name.map { [$0] } ?? [])
    }

    /// The label, cut short in a compact style so a long song title doesn't
    /// stretch the bar (the whole of it shows under the pointer).
    private var shownLabel: String {
        // a long song title or window name is cut short anywhere; in a
        // compact style, shorter still
        let limit = shortened ? BarFit.shortLength : compact ? 30 : 46
        guard model.label.count > limit else { return model.label }
        return String(model.label.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Kept in compact styles: what you read rather than glance at, and
    /// anything without an icon to stand for it.
    private var keepsLabel: Bool {
        if model.icon?.isEmpty ?? true { return true }
        switch model.spec.type {
        case "clock", "front_app", "workspaces", "text": return true
        case let type where AddOns.all.contains(where: { $0.labelledWidgets.contains(type) }): return true
        default: return model.name == "now_playing"
        }
    }

    /// The clock, in Dusk: tonight's moon instead of its icon.
    private var duskMoon: Bool { model.spec.type == "clock" && Dusk.isDusk(theme) }

    private var label: Text {
        Text(model.label).font(.custom(appearance.fontFamily, size: appearance.fontSize))
    }

    @State private var jolt: CGFloat = 0

    /// A quick sideways jolt, the way a glitching picture jumps.
    private func glitch() {
        let steps: [(Double, CGFloat)] = [(0, -2.5), (0.05, 2), (0.1, -1), (0.15, 0)]
        for (delay, x) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { jolt = x }
        }
    }

    private var iconFontName: String {
        model.iconFont ?? appearance.iconFontFamily ?? appearance.fontFamily
    }

    private var iconColor: Color {
        model.iconColor?.color ?? theme.accent?.color ?? .white
    }

    private var labelColor: Color {
        model.labelColor?.color ?? theme.highlight?.color ?? .white
    }
}

/// Which way a hovered widget's label opens out over its neighbours: away
/// from the screen's edge, or from the notch it would vanish under.
private struct BarCalloutEdgeKey: EnvironmentKey {
    static let defaultValue: HorizontalEdge = .trailing
}

/// What that label is drawn on; nil for the bar's own colour, made solid.
private struct BarCalloutFillKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    var barCalloutEdge: HorizontalEdge {
        get { self[BarCalloutEdgeKey.self] }
        set { self[BarCalloutEdgeKey.self] = newValue }
    }

    var barCalloutFill: Color? {
        get { self[BarCalloutFillKey.self] }
        set { self[BarCalloutFillKey.self] = newValue }
    }
}

extension View {
    /// Labels of widgets in here open out to `edge`.
    func calloutsOpen(_ edge: HorizontalEdge) -> some View {
        environment(\.barCalloutEdge, edge)
    }
}

/// For pictures of the bar (`kshell --render out.png --hover cpu`): a widget
/// shown as if under the pointer.
public enum BarPreview {
    public static var hovering: String?
}

/// A neon tube striking up: on appearing, a stutter of dark and light before
/// it holds steady. The bar's active pill does this as it lands somewhere new.
private struct NeonStrikeUp: ViewModifier {
    @State private var level: Double = 0

    func body(content: Content) -> some View {
        content
            .opacity(level)
            .onAppear {
                let steps: [(Double, Double)] = [(0, 1), (0.05, 0.25), (0.1, 0.9), (0.16, 0.4), (0.22, 1)]
                for (delay, value) in steps {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { level = value }
                }
            }
    }
}
