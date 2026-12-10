import AppKit
import SwiftUI

// MARK: - the launcher

/// The bar deck (alt-shift-s): every way of cutting the bar as a card in a
/// fanned hand along the bottom of the screen, like the wallpaper and theme
/// decks. Each card is a little desktop in that style — your wallpaper, the
/// notch, the bar and two windows tiled clear of it — and the real bar tries
/// on whichever card is in the middle as the hand slides, so what you see at
/// the top of the screen is the card. Return keeps it; escape puts the old
/// one back.
public final class BarDeck {
    private let viewModel: BarViewModel
    private let tryOn: (BarStyle?) -> Void
    private let use: (BarStyle) -> Void
    private let themes: () -> ThemeLauncherConfig
    private var panel: DeckPanel?
    private var model: BarDeckModel?

    public init(viewModel: BarViewModel, themes: @escaping () -> ThemeLauncherConfig,
                tryOn: @escaping (BarStyle?) -> Void, use: @escaping (BarStyle) -> Void) {
        self.viewModel = viewModel
        self.themes = themes
        self.tryOn = tryOn
        self.use = use
    }

    public var visible: Bool { panel != nil }

    private let opening = MenuOpening()

    public func toggle() { panel == nil && !opening.waiting ? show() : hide() }

    public func show() {
        guard panel == nil, !opening.waiting else { return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let wait = OpenMenu.opening(self, closing: OpenMenu.deckClosing) { [weak self] in self?.hide() }
        // the menu open before it folds away first
        opening.after(wait) { [weak self] in
            guard let self else { return }

            let model = BarDeckModel(
                wearing: viewModel.configured.style,
                trying: viewModel.appearance.style,
                notch: BarPanel.notchWidth(for: screen, config: viewModel.appearance),
                screen: screen.frame.size
            )
            model.onTry = { [weak self] style in self?.tryOn(style) }
            model.onUse = { [weak self] style in
                self?.use(style)
                self?.hide(keeping: true)
            }
            model.onClose = { [weak self] in self?.hide() }
            let panel = DeckPanel(screen: screen, content: BarDeckView(model: model, viewModel: viewModel))
            panel.onScroll = { [weak model] step in model?.step(step) }
            self.model = model
            self.panel = panel
            panel.present()
            model.open()

            // the cards are drawn over whatever is on the desktop now
            let config = themes()
            Task.detached(priority: .userInitiated) {
                let image = Chameleon.currentWallpaper(config: config).flatMap { DeckThumbs.thumbnail(of: $0) }
                await MainActor.run { [weak model] in
                    withAnimation(.easeOut(duration: 0.3)) { model?.wallpaper = image }
                }
            }
        }
    }

    public func hide() { hide(keeping: false) }

    /// Put the deck away; unless the middle card was kept, the bar goes back
    /// to the style it had.
    private func hide(keeping: Bool) {
        if opening.cancel() {
            OpenMenu.closed(self)
            return
        }
        guard let panel, let model else { return }
        self.panel = nil
        self.model = nil
        OpenMenu.closed(self)
        model.close()
        if !keeping { tryOn(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { panel.orderOut(nil) }
    }
}

// MARK: - the styles

final class BarDeckModel: ObservableObject {
    let styles = BarStyle.allCases
    @Published var index = 0
    @Published var position: Double = 0
    @Published var dealt = false
    /// The deck put aside to see the whole screen with the bar tried on.
    @Published var peeking = false
    @Published var wallpaper: NSImage?

    /// The style the config has.
    let wearing: BarStyle
    /// The display's notch, 0 without one.
    let notch: CGFloat
    let screen: CGSize
    var onTry: (BarStyle) -> Void = { _ in }
    var onUse: (BarStyle) -> Void = { _ in }
    var onClose: () -> Void = {}
    private var trying: DispatchWorkItem?

    init(wearing: BarStyle, trying: BarStyle, notch: CGFloat, screen: CGSize) {
        self.wearing = wearing
        self.notch = notch
        self.screen = screen
        index = styles.firstIndex(of: trying) ?? 0
        position = Double(index)
    }

    var selected: BarStyle { styles[index] }

    func open() { DispatchQueue.main.async { self.dealt = true } }

    func close() {
        trying?.cancel()
        peeking = false
        dealt = false
    }

    func select(_ target: Int) {
        let clamped = max(0, min(styles.count - 1, target))
        withAnimation(.spring(response: 0.44, dampingFraction: 0.8)) {
            index = clamped
            position = Double(clamped)
        }
        tryItOn()
    }

    func step(_ delta: Int) { select(index + delta) }

    func drag(to value: Double) { position = max(-0.4, min(Double(styles.count) - 0.6, value)) }

    func random() {
        var pick = index
        while pick == index { pick = Int.random(in: 0..<styles.count) }
        select(pick)
    }

    func togglePeek() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { peeking.toggle() }
    }

    func use() { onUse(selected) }

    /// The real bar tries the middle card on once the hand settles, so
    /// sliding past a few doesn't rebuild the bar for each.
    private func tryItOn() {
        trying?.cancel()
        let style = selected
        let work = DispatchWorkItem { [weak self] in self?.onTry(style) }
        trying = work
        // once the slide has all but settled: a bar rebuilt mid-slide stutters it
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
}

// MARK: - the view

struct BarDeckView: View {
    @ObservedObject var model: BarDeckModel
    @ObservedObject var viewModel: BarViewModel
    @FocusState private var focused: Bool
    @State private var dragFrom: Double?

    private var font: String { viewModel.appearance.fontFamily }
    private var accent: Color { viewModel.theme.accent?.color ?? .white }
    private var highlight: Color { viewModel.theme.highlight?.color ?? accent }

    var body: some View {
        GeometryReader { geo in
            let m = DeckMetrics(size: geo.size, aspect: 0.7)
            ZStack {
                scrim
                glow(m)
                deck(m)
                    .offset(y: model.peeking ? m.cardHeight * 1.5 : 0)
                    .opacity(model.peeking ? 0 : 1)
                header(m)
                    .opacity(model.peeking ? 0 : 1)
                info(m)
                    .opacity(model.peeking ? 0 : 1)
                if model.peeking { peekCard(m) }
                hints(m)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .modifier(BarDeckKeys(model: model, escape: escape))
        .onAppear { refocus() }
        .onPanelKey { refocus() }
    }

    // MARK: layers

    /// Darkened only along the bottom, under the hand: the top of the screen,
    /// where the bar is trying the card on, stays clear.
    private var scrim: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0.07),
            .init(color: .black.opacity(0.35), location: 0.2),
            .init(color: .black.opacity(0.62), location: 0.5),
            .init(color: .black.opacity(0.86), location: 1),
        ], startPoint: .top, endPoint: .bottom)
        .opacity(model.dealt && !model.peeking ? 1 : 0)
        .animation(.easeInOut(duration: 0.3), value: model.dealt)
        .animation(.easeInOut(duration: 0.3), value: model.peeking)
        .contentShape(Rectangle())
        .onTapGesture { escape() }
    }

    private func glow(_ m: DeckMetrics) -> some View {
        ZStack {
            Ellipse()
                .fill(RadialGradient(colors: [accent.opacity(0.5), .clear], center: .center,
                                     startRadius: 0, endRadius: m.cardWidth * 1.1))
                .frame(width: m.cardWidth * 2.8, height: m.cardHeight * 1.6)
                .offset(x: -m.cardWidth * 0.25)
            Ellipse()
                .fill(RadialGradient(colors: [highlight.opacity(0.32), .clear], center: .center,
                                     startRadius: 0, endRadius: m.cardWidth * 0.9))
                .frame(width: m.cardWidth * 2.2, height: m.cardHeight * 1.4)
                .offset(x: m.cardWidth * 0.35, y: m.cardHeight * 0.1)
        }
        .blur(radius: 30)
        .position(x: m.centre.x, y: m.centre.y + m.cardHeight * 0.15)
        .opacity(model.dealt && !model.peeking ? 1 : 0)
        .animation(.easeInOut(duration: 0.3), value: model.dealt)
        .animation(.easeInOut(duration: 0.3), value: model.peeking)
        .allowsHitTesting(false)
    }

    private func deck(_ m: DeckMetrics) -> some View {
        ZStack {
            ForEach(Array(model.styles.enumerated()), id: \.element) { i, style in
                placedCard(style, at: i, m)
            }
        }
        .position(m.centre)
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    if dragFrom == nil { dragFrom = model.position }
                    model.drag(to: (dragFrom ?? 0) - Double(value.translation.width / m.spacing))
                }
                .onEnded { value in
                    let landing = (dragFrom ?? model.position) - Double(value.predictedEndTranslation.width / m.spacing)
                    dragFrom = nil
                    model.select(Int(landing.rounded()))
                }
        )
    }

    private func placedCard(_ style: BarStyle, at i: Int, _ m: DeckMetrics) -> some View {
        let offset = Double(i) - model.position
        let away = min(Double(abs(i - model.index)), 8)
        let deal = Animation.spring(response: 0.62, dampingFraction: 0.8).delay(model.dealt ? 0.03 * away : 0.015 * away)
        let card = BarStyleCard(style: style, wallpaper: model.wallpaper, theme: viewModel.theme,
                                font: font, notch: model.notch / max(model.screen.width, 1),
                                selected: i == model.index, wearing: style == model.wearing,
                                width: m.cardWidth, height: m.cardHeight)
        return card
            .modifier(ArcPlacement(offset: offset, metrics: m))
            .modifier(Dealt(dealt: model.dealt, offset: Double(i - model.index), height: m.size.height))
            .animation(deal, value: model.dealt)
            .zIndex(-abs(offset))
            .onTapGesture {
                if i == model.index { model.use() } else { model.select(i) }
            }
    }

    private func header(_ m: DeckMetrics) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "menubar.rectangle").font(.system(size: 11, weight: .semibold))
            Text("Bar styles").font(.custom(font, size: 12.5).weight(.semibold))
            Text("\(model.styles.count)").font(.custom(font, size: 12)).opacity(0.55)
            Text("·").opacity(0.4)
            Text("using \(model.wearing.title)").font(.custom(font, size: 11.5)).opacity(0.7)
        }
        .foregroundColor(.white.opacity(0.9))
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .position(x: m.centre.x, y: m.centre.y - m.cardHeight / 2 - 74)
        .opacity(model.dealt ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: model.dealt)
    }

    /// The middle card's name, what it is, and what it does round the notch.
    private func info(_ m: DeckMetrics) -> some View {
        let style = model.selected
        return VStack(spacing: 8) {
            Text(style.title)
                .font(.custom(font, size: 19).weight(.semibold))
                .foregroundStyle(LinearGradient(colors: [accent, highlight], startPoint: .leading, endPoint: .trailing))
                .shadow(color: accent.opacity(0.5), radius: 10)
                .id("name-" + style.rawValue)
                .transition(.opacity)
            Text(style.blurb)
                .font(.custom(font, size: 11))
                .foregroundColor(.white.opacity(0.65))
                .id("blurb-" + style.rawValue)
                .transition(.opacity)
            HStack(spacing: 6) {
                ForEach(BarStyleCard.traits(of: style, notch: model.notch > 0), id: \.0) { text, symbol in
                    BarDeckChip(text: text, symbol: symbol, colour: accent, font: font)
                }
            }
            .id("traits-" + style.rawValue)
            .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.2), value: style)
        .position(x: m.centre.x, y: m.centre.y + m.cardHeight / 2 + 66)
        .opacity(model.dealt ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: model.dealt)
    }

    /// While peeking: a little card in the middle of the screen saying which
    /// style the bar is wearing, out of the way of top and bottom alike.
    private func peekCard(_ m: DeckMetrics) -> some View {
        VStack(spacing: 6) {
            Text(model.selected.title)
                .font(.custom(font, size: 17).weight(.semibold))
                .foregroundStyle(LinearGradient(colors: [accent, highlight], startPoint: .leading, endPoint: .trailing))
            Text(model.selected.blurb).font(.custom(font, size: 11)).foregroundColor(.white.opacity(0.7))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(accent.opacity(0.4), lineWidth: 1))
        .position(x: m.size.width / 2, y: m.size.height * 0.5)
        .transition(.scale(scale: 0.9).combined(with: .opacity))
        .contentShape(Rectangle())
        .onTapGesture { model.togglePeek() }
    }

    private func hints(_ m: DeckMetrics) -> some View {
        var keys: [(String, String)] = [model.peeking ? ("←→", "next style") : ("←→ h l", "browse")]
        keys.append(("⏎", "keep it"))
        if model.peeking {
            keys.append(("space", "back"))
        } else {
            keys += [("space", "peek"), ("1–8", "jump"), ("r", "surprise me"), ("esc", "put it back")]
        }
        return HStack(spacing: 14) {
            ForEach(keys, id: \.0) { key, what in
                HStack(spacing: 5) {
                    Text(key)
                        .font(.custom(font, size: 10.5).weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.14)))
                    Text(what).font(.custom(font, size: 10.5)).opacity(0.7)
                }
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial.opacity(model.peeking ? 1 : 0), in: Capsule())
        // above a dock, when one is being tried on
        .position(x: m.size.width / 2, y: m.size.height - (model.peeking && model.selected == .dock ? 92 : 30))
        .opacity(model.dealt ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: model.dealt)
        .animation(.easeInOut(duration: 0.25), value: model.peeking)
    }

    private func escape() {
        if model.peeking { model.togglePeek() } else { model.onClose() }
    }

    private func refocus() {
        DispatchQueue.main.async { focused = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
    }
}

private struct BarDeckChip: View {
    let text: String
    let symbol: String
    let colour: Color
    let font: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
            Text(text).font(.custom(font, size: 10.5))
        }
        .foregroundColor(.white.opacity(0.85))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(colour.opacity(0.18)))
        .overlay(Capsule().strokeBorder(colour.opacity(0.5), lineWidth: 1))
    }
}

/// The deck's keys, apart from the view so each type-checks quickly.
private struct BarDeckKeys: ViewModifier {
    @ObservedObject var model: BarDeckModel
    let escape: () -> Void

    func body(content: Content) -> some View {
        content
            .onKeyPress(.leftArrow, phases: .held) { _ in model.step(-1); return .handled }
            .onKeyPress(.rightArrow, phases: .held) { _ in model.step(1); return .handled }
            .onKeyPress("h", phases: .held) { _ in model.step(-1); return .handled }
            .onKeyPress("l", phases: .held) { _ in model.step(1); return .handled }
            .onKeyPress(.upArrow, phases: .held) { _ in model.step(-1); return .handled }
            .onKeyPress(.downArrow, phases: .held) { _ in model.step(1); return .handled }
            .onKeyPress("k", phases: .held) { _ in model.step(-1); return .handled }
            .onKeyPress("j", phases: .held) { _ in model.step(1); return .handled }
            .onKeyPressOnce("g") { model.select(0); return .handled }
            .onKeyPressOnce("G") { model.select(model.styles.count - 1); return .handled }
            .onKeyPressOnce("r") { model.random(); return .handled }
            .onKeyPressOnce(.space) { model.togglePeek(); return .handled }
            .onKeyPressOnce("p") { model.togglePeek(); return .handled }
            .onKeyPressOnce(.return) { model.use(); return .handled }
            .onKeyPress(.escape) { escape(); return .handled }
            .onKeyPress(characters: .decimalDigits, phases: .down) { press in
                guard let n = Int(press.characters), n >= 1 else { return .ignored }
                model.select(n - 1)
                return .handled
            }
            .onExitCommand { escape() }
    }
}

// MARK: - a card

/// One style's card: a little desktop wearing it — your wallpaper, the notch,
/// the bar, two windows tiled clear of it — with its name along the foot.
struct BarStyleCard: View {
    let style: BarStyle
    let wallpaper: NSImage?
    let theme: Theme
    let font: String
    /// The notch's width as a share of the screen's, 0 without one.
    let notch: CGFloat
    let selected: Bool
    let wearing: Bool
    let width: CGFloat
    let height: CGFloat

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }
    private var accent: Color { theme.accent?.color ?? .white }
    static let foot: CGFloat = 46

    var body: some View {
        VStack(spacing: 0) {
            BarSketch(style: style, wallpaper: wallpaper, theme: theme, notch: notch,
                      size: CGSize(width: width, height: height - Self.foot))
            footer
        }
        .frame(width: width, height: height)
        .background(Color(white: 0.06))
        .clipShape(shape)
        // one picture rather than a few hundred shapes: sliding the hand moves
        // eight images, and the dimming round the curve is done once a card
        .drawingGroup()
        .overlay(LinearGradient(colors: [.white.opacity(0.1), .clear], startPoint: .topLeading,
                                endPoint: UnitPoint(x: 0.55, y: 0.45)).clipShape(shape).allowsHitTesting(false))
        .overlay(shape.strokeBorder(selected ? accent : .white.opacity(0.18), lineWidth: selected ? 2 : 1))
        .shadow(color: selected ? accent.opacity(0.5) : .black.opacity(0.55),
                radius: selected ? 28 : 16, y: selected ? 10 : 12)
        .animation(.easeOut(duration: 0.2), value: selected)
        .contentShape(shape)
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(style.title)
                    .font(.custom(font, size: 14.5).weight(.semibold))
                    .foregroundColor(.white)
                Text(style.blurb)
                    .font(.custom(font, size: 9.5))
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if wearing { badge("IN USE", symbol: "checkmark", tint: accent) }
            if style.clearsNotch && notch > 0 { badge("NOTCH-SAFE", symbol: "checkmark.shield", tint: .white) }
        }
        .padding(.horizontal, 13)
        .frame(height: Self.foot)
        .background(
            LinearGradient(colors: [Color(white: 0.1), Color(white: 0.05)], startPoint: .top, endPoint: .bottom)
        )
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
    }

    private func badge(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 8, weight: .bold))
            Text(text).font(.custom(font, size: 8.5).weight(.bold))
        }
        .foregroundColor(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(tint.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 0.6))
        .fixedSize()
    }

    /// What sets a style apart, for the chips under the hand.
    static func traits(of style: BarStyle, notch: Bool) -> [(String, String)] {
        var out: [(String, String)] = []
        if notch {
            switch style {
            case .float: out.append(("hangs below the notch", "arrow.down.to.line"))
            case .split, .pills: out.append(("clear of the notch", "checkmark.shield"))
            case .notch: out.append(("grows out of the notch", "rectangle.topthird.inset.filled"))
            case .dock: out.append(("nowhere near the notch", "checkmark.shield"))
            default: out.append(("runs behind the notch", "rectangle.split.3x1"))
            }
        }
        switch style {
        case .plate: out.append(("cut in the theme's own shape", "paintbrush.pointed"))
        case .pills, .notch, .dock: out.append(("as long as its widgets", "arrow.left.and.right"))
        case .bare: out.append(("no glass", "eye"))
        case .strip: out.append(("edge to edge", "arrow.left.and.right"))
        case .split: out.append(("two halves", "square.split.2x1"))
        case .float: out.append(("rounded, with a shadow", "square.on.square"))
        }
        if style == .dock { out.append(("along the bottom", "dock.rectangle")) }
        return out
    }
}

// MARK: - the sketch

/// A desktop in miniature wearing `style`: drawn to read at card size rather
/// than to scale, so the bar is a touch thicker than it really is.
struct BarSketch: View {
    let style: BarStyle
    let wallpaper: NSImage?
    let theme: Theme
    let notch: CGFloat
    let size: CGSize

    private var u: CGFloat { size.width / 100 }
    /// The bar's thickness.
    private var bh: CGFloat { u * 6.4 }
    private var notchSize: CGSize { notch > 0 ? CGSize(width: size.width * notch, height: bh * 0.94) : .zero }
    private var notchRect: CGRect {
        CGRect(x: (size.width - notchSize.width) / 2, y: 0, width: notchSize.width, height: notchSize.height)
    }

    private var accent: Color { theme.accent?.color ?? .white }
    private var highlight: Color { theme.highlight?.color ?? accent }
    private var fg: Color { theme.foreground?.color ?? .white }
    private var dim: Color { theme.dim?.color ?? .gray }
    private var mid: Color { theme.mid?.color ?? highlight }
    private var tint: Color {
        guard let bg = theme.background else { return Color.black.opacity(0.45) }
        return Color(nsColor: NSColor(srgbRed: bg.r, green: bg.g, blue: bg.b, alpha: 1)).opacity(max(bg.a, 0.5))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            backdrop
            windows
            bar
            if notch > 0 {
                NotchShape()
                    .fill(Color.black)
                    .frame(width: notchSize.width, height: notchSize.height)
                    .offset(x: notchRect.minX)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    private var backdrop: some View {
        ZStack {
            LinearGradient(colors: [tint, Color.black], startPoint: .top, endPoint: .bottom)
            if let wallpaper {
                Image(nsImage: wallpaper)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .transition(.opacity)
            }
            Color.black.opacity(0.12)
        }
        .frame(width: size.width, height: size.height)
    }

    /// Where windows may go: below (or above) the bar, a gap off it.
    private var windowArea: CGRect {
        let g = u * 1.6
        var top = g, bottom = size.height - g
        switch style {
        case .float: top = notchSize.height + u * 1.0 + bh + g
        case .split, .pills: top = u * 0.8 + bh + g
        case .notch: top = bh * 1.1 + g
        case .dock: bottom = size.height - (bh * 1.25 + u * 1.4) - g; top = max(notchSize.height, g) + g * 0.5
        default: top = bh + g
        }
        return CGRect(x: g, y: top, width: size.width - g * 2, height: max(bottom - top, 10))
    }

    private var windows: some View {
        let area = windowArea
        let g = u * 1.4
        let leftWidth = (area.width - g) * 0.56
        return ZStack(alignment: .topLeading) {
            SketchWindow(theme: theme, lines: 7, u: u)
                .frame(width: leftWidth, height: area.height)
                .offset(x: area.minX, y: area.minY)
            SketchWindow(theme: theme, lines: 4, u: u)
                .frame(width: area.width - g - leftWidth, height: area.height)
                .offset(x: area.minX + leftWidth + g, y: area.minY)
        }
    }

    @ViewBuilder
    private var bar: some View {
        switch style {
        case .strip: strip
        case .plate: plate
        case .float: float
        case .split: split
        case .pills: pills
        case .notch: notchWings
        case .bare: bare
        case .dock: dock
        }
    }

    // MARK: each style

    private var strip: some View {
        content(width: size.width, height: bh)
            .background(glass(Rectangle()))
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [accent.opacity(0), accent.opacity(0.8), highlight.opacity(0.8), accent.opacity(0)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 1)
            }
    }

    private var plate: some View {
        let inset = u * 1.8
        return content(width: size.width - inset * 2, height: bh)
            .background(glass(HangingPlate(fillet: u * 1.4, radius: u * 1.8)))
            .overlay(HangingPlate(fillet: u * 1.4, radius: u * 1.8).stroke(accent.opacity(0.55), lineWidth: 1))
            .offset(x: inset)
    }

    private var float: some View {
        let inset = u * 1.2
        let shape = RoundedRectangle(cornerRadius: u * 1.6, style: .continuous)
        return content(width: size.width - inset * 2, height: bh)
            .background(glass(shape))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), accent.opacity(0.3)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: u * 1.2, y: u * 0.5)
            .offset(x: inset, y: notchSize.height + u * 1.0)
    }

    private var split: some View {
        let edge = u * 1.0, gap = u * 1.3
        let middle = notch > 0 ? notchSize.width + gap * 2 : gap * 1.4
        let half = (size.width - edge * 2 - middle) / 2
        let shape = RoundedRectangle(cornerRadius: u * 1.4, style: .continuous)
        return HStack(spacing: middle) {
            runs(.left).padding(.horizontal, u * 1.6)
                .frame(width: half, height: bh, alignment: .leading)
                .background(glass(shape))
                .overlay(shape.strokeBorder(.white.opacity(0.22), lineWidth: 1))
            runs(.right).padding(.horizontal, u * 1.6)
                .frame(width: half, height: bh, alignment: .trailing)
                .background(glass(shape))
                .overlay(shape.strokeBorder(.white.opacity(0.22), lineWidth: 1))
        }
        .shadow(color: .black.opacity(0.4), radius: u, y: u * 0.4)
        .offset(x: edge, y: u * 0.8)
    }

    private var pills: some View {
        let edge = u * 1.0
        let middle = notch > 0 ? notchSize.width + u * 2.4 : u * 2
        let half = (size.width - edge * 2 - middle) / 2
        return HStack(spacing: middle) {
            HStack(spacing: u * 0.9) {
                pill { workspaces }
                pill { block(u * 7, fg) }
                pill { icon("music.note", mid); block(u * 9, fg.opacity(0.8)) }
            }
            .frame(width: half, alignment: .leading)
            HStack(spacing: u * 0.9) {
                pill { icon("cup.and.saucer.fill", dim); icon("bell.fill", dim) }
                pill { icon("wifi", accent) }
                pill { icon("battery.75percent", accent); block(u * 3, fg) }
                pill { icon("clock", mid); block(u * 6.5, fg) }
            }
            .frame(width: half, alignment: .trailing)
        }
        .frame(height: bh)
        .shadow(color: .black.opacity(0.4), radius: u, y: u * 0.4)
        .offset(x: edge, y: u * 0.8)
    }

    private func pill<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: u * 0.8) { content() }
            .padding(.horizontal, u * 1.3)
            .frame(height: bh * 0.84)
            .background(glass(Capsule()))
            .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 1))
    }

    private var notchWings: some View {
        let core = notch > 0 ? notchSize.width : u * 3
        let wing = u * 25
        let from = (size.width - core) / 2 - wing
        let to = (size.width + core) / 2 + wing
        let h = bh * 1.1
        return ZStack(alignment: .topLeading) {
            WingsShape(from: from, to: to, fillet: u * 1.3, radius: u * 2, height: h)
                .fill(Color.black)
            WingsShape(from: from, to: to, fillet: u * 1.3, radius: u * 2, height: h)
                .stroke(LinearGradient(colors: [accent.opacity(0), accent.opacity(0.7), accent.opacity(0)],
                                       startPoint: .leading, endPoint: .trailing), lineWidth: 1)
            HStack(spacing: 0) {
                runs(.left, short: true).frame(width: wing - u * 1.6, alignment: .trailing)
                Color.clear.frame(width: core + u * 3.2)
                runs(.right, short: true).frame(width: wing - u * 1.6, alignment: .leading)
            }
            .frame(height: h)
            .offset(x: from + u * 1.6 - u * 1.6 + u * 0)
        }
        .frame(width: size.width, height: h + 2, alignment: .topLeading)
    }

    private var bare: some View {
        content(width: size.width, height: bh)
            .shadow(color: .black.opacity(0.8), radius: 1.5, y: 0.5)
            .background(LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom))
    }

    private var dock: some View {
        let h = bh * 1.25
        let shape = RoundedRectangle(cornerRadius: u * 2.2, style: .continuous)
        return HStack(spacing: u * 1.5) {
            runs(.left, short: true)
            Circle().fill(accent.opacity(0.6)).frame(width: u * 0.7, height: u * 0.7)
            runs(.right, short: true)
        }
        .padding(.horizontal, u * 2.4)
        .frame(height: h)
        .background(glass(shape))
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), accent.opacity(0.3)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: u * 1.2, y: u * 0.5)
        .frame(width: size.width, height: size.height, alignment: .bottom)
        .offset(y: -u * 1.4)
    }

    // MARK: pieces

    /// The bar's glass in miniature: its tint, a sheen from above. (A real
    /// material here would frost the desktop behind the deck, not the card.)
    private func glass<S: Shape>(_ shape: S) -> some View {
        shape.fill(tint)
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.1), .clear], startPoint: .top, endPoint: .bottom)))
    }

    private enum Side { case left, right }

    /// The bar's contents across `width`, either side of the notch.
    private func content(width: CGFloat, height: CGFloat) -> some View {
        HStack(spacing: 0) {
            runs(.left).padding(.leading, u * 1.8)
            Spacer(minLength: notch > 0 ? notchSize.width + u * 2 : u * 2)
            runs(.right).padding(.trailing, u * 1.8)
        }
        .frame(width: width, height: height)
    }

    @ViewBuilder
    private func runs(_ side: Side, short: Bool = false) -> some View {
        switch side {
        case .left:
            HStack(spacing: u * 1.1) {
                icon("applelogo", accent)
                workspaces
                if !short {
                    Image(systemName: "chevron.right").font(.system(size: bh * 0.26, weight: .bold)).foregroundColor(dim)
                }
                block(u * 6, fg)
                if !short {
                    icon("music.note", mid)
                    block(u * 8, fg.opacity(0.75))
                }
            }
        case .right:
            HStack(spacing: u * 1.1) {
                if !short {
                    icon("cup.and.saucer.fill", dim)
                    icon("bell.fill", dim)
                }
                icon("wifi", accent)
                icon("battery.75percent", accent)
                icon("clock", mid)
                block(u * 6.5, fg)
            }
        }
    }

    private var workspaces: some View {
        HStack(spacing: u * 0.55) {
            ForEach(0..<4, id: \.self) { i in
                if i == 1 {
                    Capsule().fill(mid).frame(width: bh * 0.42, height: bh * 0.22)
                } else {
                    Circle().fill(accent.opacity(0.75)).frame(width: bh * 0.2, height: bh * 0.2)
                }
            }
        }
    }

    private func icon(_ symbol: String, _ colour: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: bh * 0.36, weight: .semibold))
            .foregroundColor(colour)
    }

    private func block(_ width: CGFloat, _ colour: Color) -> some View {
        Capsule().fill(colour.opacity(0.8)).frame(width: width, height: bh * 0.2)
    }
}

/// A window in miniature: traffic lights and a few lines of code in the
/// theme's colours, on dark glass.
private struct SketchWindow: View {
    let theme: Theme
    let lines: Int
    let u: CGFloat

    var body: some View {
        let accent = theme.accent?.color ?? .white
        let highlight = theme.highlight?.color ?? accent
        let mid = theme.mid?.color ?? highlight
        let dim = theme.dim?.color ?? .gray
        let colours = [accent, highlight, mid, dim]
        let widths: [CGFloat] = [0.5, 0.72, 0.36, 0.6, 0.44, 0.66, 0.3, 0.52]
        let shape = RoundedRectangle(cornerRadius: u * 1.4, style: .continuous)
        return GeometryReader { geo in
            VStack(alignment: .leading, spacing: u * 1.0) {
                HStack(spacing: u * 0.6) {
                    Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: u * 1.1, height: u * 1.1)
                    Circle().fill(Color(red: 1, green: 0.74, blue: 0.18)).frame(width: u * 1.1, height: u * 1.1)
                    Circle().fill(Color(red: 0.16, green: 0.8, blue: 0.25)).frame(width: u * 1.1, height: u * 1.1)
                }
                .padding(.bottom, u * 0.4)
                ForEach(0..<lines, id: \.self) { i in
                    HStack(spacing: u * 0.6) {
                        Capsule().fill(colours[i % colours.count].opacity(0.85))
                            .frame(width: geo.size.width * 0.12, height: u * 0.75)
                        Capsule().fill(Color.white.opacity(0.35))
                            .frame(width: geo.size.width * widths[i % widths.count] * 0.7, height: u * 0.75)
                    }
                    .padding(.leading, i % 3 == 1 ? u * 2 : 0)
                }
            }
            .padding(u * 1.6)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .background(shape.fill(Color.black.opacity(0.34)))
        .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.8))
        .clipShape(shape)
    }
}

/// The notch in miniature: square at the top, rounded at the foot, with the
/// screen's edge curving into it.
private struct NotchShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.height * 0.35, rect.width / 4)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX - r * 0.6, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + r * 0.6), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + r * 0.6))
        p.addQuadCurve(to: CGPoint(x: rect.maxX + r * 0.6, y: rect.minY), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// A plate hanging from the top edge: curved fillets where it leaves the
/// edge, rounded corners at its foot.
private struct HangingPlate: Shape {
    let fillet: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let f = fillet, r = min(radius, rect.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX - f, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + f), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + f))
        p.addQuadCurve(to: CGPoint(x: rect.maxX + f, y: rect.minY), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}
