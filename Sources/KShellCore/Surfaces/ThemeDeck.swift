import AppKit
import SwiftUI

// MARK: - the launcher

/// The theme deck: every theme as a card in a fanned hand along the bottom of
/// the screen, like the wallpaper deck — its wallpaper, its name and its
/// palette, each card lit in its own accent. Left and right slide the hand;
/// up and down turn the middle card through its variants; space shows the
/// theme across the whole screen — its wallpaper, a bar and a terminal in its
/// colours — and return puts it on everywhere.
public final class ThemeDeck {
    private let viewModel: BarViewModel
    private let themes: () -> ThemeLauncherConfig
    private let reload: () -> Void
    private var panel: DeckPanel?
    private var model: ThemeDeckModel?

    public init(viewModel: BarViewModel, themes: @escaping () -> ThemeLauncherConfig, reload: @escaping () -> Void) {
        self.viewModel = viewModel
        self.themes = themes
        self.reload = reload
        // every theme's picture at card size, made once in the background
        DispatchQueue.global(qos: .background).async {
            for theme in themes().themes.map(Chameleon.dressedForPicker) {
                if let path = theme.wallpaper { _ = DeckThumbs.thumbnail(of: KShellPaths.resolve(path)) }
            }
        }
    }

    public var visible: Bool { panel != nil }

    private let opening = MenuOpening()

    public func toggle() { panel == nil && !opening.waiting ? show() : hide() }

    public func show() {
        guard panel == nil, !opening.waiting else { return }
        let config = themes()
        guard !config.themes.isEmpty else { return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let wait = OpenMenu.opening(self, closing: OpenMenu.deckClosing) { [weak self] in self?.hide() }
        // the menu open before it folds away first
        opening.after(wait) { [weak self] in
            guard let self else { return }

            let model = ThemeDeckModel(config: config, wearing: viewModel.theme.name)
            model.onClose = { [weak self] in self?.hide() }
            model.onApplied = { [weak self] in self?.reload() }
            let panel = DeckPanel(screen: screen, content: ThemeDeckView(model: model, viewModel: viewModel))
            panel.onScroll = { [weak model] step in model?.step(step) }
            self.model = model
            self.panel = panel
            panel.present()
            model.open()
        }
    }

    public func hide() {
        if opening.cancel() {
            OpenMenu.closed(self)
            return
        }
        guard let panel, let model else { return }
        self.panel = nil
        self.model = nil
        OpenMenu.closed(self)
        model.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { panel.orderOut(nil) }
    }
}

// MARK: - the themes

final class ThemeDeckModel: ObservableObject {
    /// A theme and its variants: one card.
    struct Family: Identifiable {
        let id: String
        let members: [ThemeDefinition]
    }

    @Published var families: [Family]
    @Published var index = 0
    @Published var position: Double = 0
    @Published var dealt = false
    @Published var previewing = false
    /// Which member each card shows, by family.
    @Published var variant: [String: Int] = [:]
    @Published var thumbs: [String: NSImage] = [:]
    @Published var sharp: [String: NSImage] = [:]

    let config: ThemeLauncherConfig
    let wearing: String?
    var onClose: () -> Void = {}
    var onApplied: () -> Void = {}
    private var pending = Set<String>()

    init(config: ThemeLauncherConfig, wearing: String?) {
        self.config = config
        self.wearing = wearing
        let themes = config.themes.map(Chameleon.dressedForPicker)
        families = ThemeLauncherView.families(of: themes).map {
            Family(id: $0.name, members: ThemeLauncherView.members(of: $0, in: themes))
        }
        for family in families {
            if let at = family.members.firstIndex(where: { $0.name == wearing }) {
                variant[family.id] = at
                index = families.firstIndex { $0.id == family.id } ?? 0
            }
        }
        position = Double(index)
    }

    func member(of family: Family) -> ThemeDefinition {
        let at = variant[family.id] ?? 0
        return family.members.indices.contains(at) ? family.members[at] : family.members[0]
    }

    var selectedFamily: Family? { families.indices.contains(index) ? families[index] : nil }
    var selected: ThemeDefinition? { selectedFamily.map(member(of:)) }

    func open() {
        prefetch()
        DispatchQueue.main.async { self.dealt = true }
    }

    func close() {
        previewing = false
        dealt = false
    }

    // MARK: moving

    func select(_ target: Int, animated: Bool = true) {
        guard !families.isEmpty else { return }
        let clamped = max(0, min(families.count - 1, target))
        if animated {
            withAnimation(.spring(response: 0.44, dampingFraction: 0.8)) {
                index = clamped
                position = Double(clamped)
            }
        } else {
            index = clamped
            position = Double(clamped)
        }
        prefetch()
    }

    func step(_ delta: Int) { select(index + delta) }

    func drag(to value: Double) { position = max(-0.4, min(Double(families.count) - 0.6, value)) }

    func random() {
        guard families.count > 1 else { return }
        var pick = index
        while pick == index { pick = Int.random(in: 0..<families.count) }
        select(pick)
    }

    /// Turn the middle card to its next (or previous) variant.
    func turnVariant(_ delta: Int) {
        guard let family = selectedFamily, family.members.count > 1 else { return }
        let count = family.members.count
        let now = variant[family.id] ?? 0
        withAnimation(.spring(response: 0.4, dampingFraction: 0.78)) {
            variant[family.id] = ((now + delta) % count + count) % count
        }
        prefetch()
    }

    func pickVariant(_ at: Int) {
        guard let family = selectedFamily, family.members.indices.contains(at) else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.78)) { variant[family.id] = at }
        prefetch()
    }

    func togglePreview() {
        guard selected != nil else { return }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { previewing.toggle() }
        prefetch()
    }

    /// Put the middle card's theme on everywhere, once the deck has gone.
    func wear() {
        guard let picked = selected else { return }
        let theme = config.themes.first { $0.name == picked.name } ?? picked
        let config = self.config
        let applied = onApplied
        onClose()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
            _ = ThemeApplier.apply(theme, config: config)
            applied()
        }
    }

    // MARK: pictures

    static func picture(of theme: ThemeDefinition) -> URL? {
        guard let path = theme.wallpaper, !path.isEmpty else { return nil }
        return KShellPaths.resolve(path)
    }

    /// Small pictures for the cards in view and every variant of the middle
    /// one; the middle one big.
    func prefetch() {
        guard !families.isEmpty else { return }
        var wanted: [URL] = []
        for i in max(0, index - 7)...min(families.count - 1, index + 7) {
            if let url = Self.picture(of: member(of: families[i])) { wanted.append(url) }
        }
        for theme in selectedFamily?.members ?? [] {
            if let url = Self.picture(of: theme) { wanted.append(url) }
        }
        for url in wanted where thumbs[url.path] == nil && !pending.contains(url.path) {
            pending.insert(url.path)
            Task.detached(priority: .userInitiated) {
                let image = DeckThumbs.thumbnail(of: url)
                await MainActor.run {
                    self.pending.remove(url.path)
                    if let image { self.thumbs[url.path] = image }
                }
            }
        }
        if let theme = selected, let url = Self.picture(of: theme), sharp[url.path] == nil {
            Task.detached(priority: .userInitiated) {
                let image = Wallhaven.downsampled(url, maxPixel: 2400)
                await MainActor.run {
                    if self.sharp.count > 5 { self.sharp.removeAll() }
                    if let image { self.sharp[url.path] = image }
                }
            }
        }
    }

    func image(of theme: ThemeDefinition, sharp wantSharp: Bool = false) -> NSImage? {
        guard let url = Self.picture(of: theme) else { return nil }
        return (wantSharp ? sharp[url.path] : nil) ?? thumbs[url.path] ?? sharp[url.path]
    }
}

// MARK: - colours from a theme

private extension ThemeDefinition {
    func colour(_ hex: String?, _ fallback: Color) -> Color {
        hex.flatMap { RGBA(hex: $0)?.color } ?? fallback
    }
    var accentColour: Color { colour(accent, .white) }
    var highlightColour: Color { colour(highlight, accentColour) }
    var midColour: Color { colour(mid, highlightColour) }
    var foregroundColour: Color { colour(foreground, .white) }
    var dimColour: Color { colour(dim, .gray) }
    /// The theme's ground, solid.
    var groundColour: Color {
        guard let hex = background, let rgba = RGBA(hex: String(hex.prefix(7))) else { return Color(white: 0.08) }
        return rgba.color
    }
    var paletteColours: [Color] { [accentColour, highlightColour, midColour, foregroundColour, dimColour, groundColour] }

    var kindLabel: String {
        if fromWallpaper { return "colours from your wallpaper" }
        if let shader, !shader.isEmpty { return "live wallpaper · \(shader)" }
        if liveWallpaper?.isEmpty == false { return "video wallpaper" }
        return "still wallpaper"
    }
}

// MARK: - the view

struct ThemeDeckView: View {
    @ObservedObject var model: ThemeDeckModel
    @ObservedObject var viewModel: BarViewModel
    @FocusState private var focused: Bool
    @State private var dragFrom: Double?

    private var font: String { viewModel.appearance.fontFamily }

    var body: some View {
        GeometryReader { geo in
            let m = DeckMetrics(size: geo.size)
            ZStack {
                scrim
                if model.previewing, let theme = model.selected { preview(theme, m) }
                glow(m)
                deck(m)
                    .offset(y: model.previewing ? m.cardHeight * 1.4 : 0)
                    .opacity(model.previewing ? 0 : 1)
                header(m)
                    .opacity(model.previewing ? 0 : 1)
                info(m)
                    .opacity(model.previewing ? 0 : 1)
                hints(m)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .modifier(ThemeDeckKeys(model: model, escape: escape))
        .onAppear { refocus() }
        .onPanelKey { refocus() }
    }

    // MARK: layers

    private var scrim: some View {
        ZStack {
            Color.black.opacity(0.18)
            LinearGradient(stops: [
                .init(color: .clear, location: 0.3),
                .init(color: .black.opacity(0.45), location: 0.62),
                .init(color: .black.opacity(0.8), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .opacity(model.dealt && !model.previewing ? 1 : 0)
        .animation(.easeInOut(duration: 0.3), value: model.dealt)
        .animation(.easeInOut(duration: 0.3), value: model.previewing)
        .contentShape(Rectangle())
        .onTapGesture { escape() }
    }

    /// The middle theme's accent and highlight, glowing behind the hand.
    private func glow(_ m: DeckMetrics) -> some View {
        let theme = model.selected
        return ZStack {
            Ellipse()
                .fill(RadialGradient(colors: [(theme?.accentColour ?? .clear).opacity(0.55), .clear],
                                     center: .center, startRadius: 0, endRadius: m.cardWidth * 1.1))
                .frame(width: m.cardWidth * 2.8, height: m.cardHeight * 1.6)
                .offset(x: -m.cardWidth * 0.25)
            Ellipse()
                .fill(RadialGradient(colors: [(theme?.highlightColour ?? .clear).opacity(0.35), .clear],
                                     center: .center, startRadius: 0, endRadius: m.cardWidth * 0.9))
                .frame(width: m.cardWidth * 2.2, height: m.cardHeight * 1.4)
                .offset(x: m.cardWidth * 0.35, y: m.cardHeight * 0.1)
        }
        .blur(radius: 30)
        .position(x: m.centre.x, y: m.centre.y + m.cardHeight * 0.15)
        .opacity(model.dealt && !model.previewing ? 1 : 0)
        .animation(.easeInOut(duration: 0.45), value: theme?.name)
        .animation(.easeInOut(duration: 0.3), value: model.dealt)
        .allowsHitTesting(false)
    }

    private func deck(_ m: DeckMetrics) -> some View {
        let list = model.families
        let low = max(0, Int((model.position - 6.5).rounded(.down)))
        let high = min(list.count - 1, Int((model.position + 6.5).rounded(.up)))
        return ZStack {
            if low <= high {
                ForEach(low...high, id: \.self) { i in
                    placedCard(list[i], at: i, m)
                }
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

    private func placedCard(_ family: ThemeDeckModel.Family, at i: Int, _ m: DeckMetrics) -> some View {
        let offset = Double(i) - model.position
        let away = min(Double(abs(i - model.index)), 8)
        let theme = model.member(of: family)
        let deal = Animation.spring(response: 0.62, dampingFraction: 0.8).delay(model.dealt ? 0.03 * away : 0.015 * away)
        let card = ThemeCardView(theme: theme, image: model.image(of: theme, sharp: i == model.index),
                                 selected: i == model.index,
                                 wearing: family.members.contains { $0.name == model.wearing },
                                 variants: family.members.count, font: font,
                                 width: m.cardWidth, height: m.cardHeight)
        return card
            .modifier(ArcPlacement(offset: offset, metrics: m))
            .modifier(Dealt(dealt: model.dealt, offset: Double(i - model.index), height: m.size.height))
            .animation(deal, value: model.dealt)
            .zIndex(-abs(offset))
            .onTapGesture {
                if i == model.index { model.wear() } else { model.select(i) }
            }
            .id(family.id)
    }

    private func header(_ m: DeckMetrics) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "paintpalette.fill").font(.system(size: 11, weight: .semibold))
            Text("Themes").font(.custom(font, size: 12.5).weight(.semibold))
            Text("\(model.families.count)").font(.custom(font, size: 12)).opacity(0.55)
            if let wearing = model.wearing {
                Text("·").opacity(0.4)
                Text("wearing \(wearing)").font(.custom(font, size: 11.5)).opacity(0.7)
            }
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

    /// The middle theme's name in its own colours, what kind it is, and its
    /// variants as chips.
    private func info(_ m: DeckMetrics) -> some View {
        VStack(spacing: 8) {
            if let family = model.selectedFamily {
                let theme = model.member(of: family)
                Text(theme.name)
                    .font(.custom(font, size: 19).weight(.semibold))
                    .foregroundStyle(LinearGradient(colors: [theme.accentColour, theme.highlightColour],
                                                    startPoint: .leading, endPoint: .trailing))
                    .shadow(color: theme.accentColour.opacity(0.5), radius: 10)
                    .id("name-" + theme.name)
                    .transition(.opacity)
                Text(theme.kindLabel)
                    .font(.custom(font, size: 11))
                    .foregroundColor(.white.opacity(0.6))
                if family.members.count > 1 { variantChips(family) }
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.selected?.name)
        .position(x: m.centre.x, y: m.centre.y + m.cardHeight / 2 + 62)
        .opacity(model.dealt ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: model.dealt)
    }

    private func variantChips(_ family: ThemeDeckModel.Family) -> some View {
        let at = model.variant[family.id] ?? 0
        return HStack(spacing: 5) {
            ForEach(Array(family.members.enumerated()), id: \.offset) { i, member in
                let on = i == at
                HStack(spacing: 5) {
                    Circle().fill(member.accentColour).frame(width: 7, height: 7)
                    Text(i == 0 ? (member.variant ?? "Original") : member.variantLabel)
                        .font(.custom(font, size: 10.5).weight(on ? .semibold : .regular))
                }
                .foregroundColor(on ? .white : .white.opacity(0.6))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background {
                    Capsule().fill(on ? member.accentColour.opacity(0.32) : .white.opacity(0.06))
                }
                .overlay { if on { Capsule().strokeBorder(member.accentColour.opacity(0.9), lineWidth: 1) } }
                .contentShape(Capsule())
                .onTapGesture { model.pickVariant(i) }
            }
        }
    }

    private func hints(_ m: DeckMetrics) -> some View {
        let variants = (model.selectedFamily?.members.count ?? 0) > 1
        var keys: [(String, String)] = [model.previewing ? ("←→", "next theme") : ("←→ h l", "browse")]
        if variants { keys.append(model.previewing ? ("↑↓", "variant") : ("↑↓ j k", "variants")) }
        keys.append(("⏎", "wear it"))
        if model.previewing {
            keys.append(("space", "back"))
        } else {
            keys += [("space", "preview"), ("r", "surprise me"), ("esc", "close")]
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
        .background(.ultraThinMaterial.opacity(model.previewing ? 1 : 0), in: Capsule())
        .position(x: m.size.width / 2, y: m.size.height - 30)
        .opacity(model.dealt ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: model.dealt)
        .animation(.easeInOut(duration: 0.25), value: model.previewing)
    }

    /// The theme across the whole screen: its wallpaper, and a bar and a
    /// terminal window in its colours over it.
    private func preview(_ theme: ThemeDefinition, _ m: DeckMetrics) -> some View {
        ZStack {
            if let image = model.image(of: theme, sharp: true) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: m.size.width, height: m.size.height)
                    .clipped()
                    .id(theme.name)
                    .transition(.opacity)
            } else {
                theme.groundColour
            }
            ThemeSpecimen(theme: theme, font: font, size: m.size)
                .id("specimen-" + theme.name)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
        .frame(width: m.size.width, height: m.size.height)
        .animation(.easeInOut(duration: 0.35), value: theme.name)
        .transition(.opacity.combined(with: .scale(scale: 1.03)))
        .contentShape(Rectangle())
        .onTapGesture { model.togglePreview() }
    }

    private func escape() {
        if model.previewing { model.togglePreview() } else { model.onClose() }
    }

    private func refocus() {
        DispatchQueue.main.async { focused = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
    }
}

/// The deck's keys, apart from the view so each type-checks quickly.
private struct ThemeDeckKeys: ViewModifier {
    @ObservedObject var model: ThemeDeckModel
    let escape: () -> Void

    func body(content: Content) -> some View {
        content
            .onKeyPress(.leftArrow, phases: .held) { _ in model.step(-1); return .handled }
            .onKeyPress(.rightArrow, phases: .held) { _ in model.step(1); return .handled }
            .onKeyPress("h", phases: .held) { _ in model.step(-1); return .handled }
            .onKeyPress("l", phases: .held) { _ in model.step(1); return .handled }
            .onKeyPress(.upArrow, phases: .held) { _ in model.turnVariant(-1); return .handled }
            .onKeyPress(.downArrow, phases: .held) { _ in model.turnVariant(1); return .handled }
            .onKeyPress("k", phases: .held) { _ in model.turnVariant(-1); return .handled }
            .onKeyPress("j", phases: .held) { _ in model.turnVariant(1); return .handled }
            .onKeyPressOnce("g") { model.select(0); return .handled }
            .onKeyPressOnce("G") { model.select(model.families.count - 1); return .handled }
            .onKeyPressOnce("r") { model.random(); return .handled }
            .onKeyPressOnce(.space) { model.togglePreview(); return .handled }
            .onKeyPressOnce("p") { model.togglePreview(); return .handled }
            .onKeyPressOnce(.return) { model.wear(); return .handled }
            .onKeyPress(.escape) { escape(); return .handled }
            .onExitCommand { escape() }
    }
}

/// One theme's card: its wallpaper, its name and palette along the foot, lit
/// in its own accent when it's the one in the middle.
struct ThemeCardView: View {
    let theme: ThemeDefinition
    let image: NSImage?
    let selected: Bool
    let wearing: Bool
    let variants: Int
    let font: String
    let width: CGFloat
    let height: CGFloat

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            shape.fill(theme.groundColour)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: width, height: height)
                    .clipped()
                    .id(theme.name)
                    .transition(.opacity)
            }
            LinearGradient(stops: [
                .init(color: .clear, location: 0.45),
                .init(color: theme.groundColour.opacity(0.92), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [.white.opacity(0.14), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.55, y: 0.45))
            foot
            badges
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(selected ? theme.accentColour : .white.opacity(0.18), lineWidth: selected ? 2 : 1))
        .shadow(color: selected ? theme.accentColour.opacity(0.5) : .black.opacity(0.55),
                radius: selected ? 28 : 16, y: selected ? 10 : 12)
        .animation(.easeOut(duration: 0.3), value: theme.name)
        .animation(.easeOut(duration: 0.2), value: selected)
        .contentShape(shape)
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(theme.name)
                .font(.custom(font, size: 15).weight(.semibold))
                .foregroundColor(theme.foregroundColour)
                .shadow(color: .black.opacity(0.5), radius: 4)
                .lineLimit(1)
            HStack(spacing: 4) {
                ForEach(Array(theme.paletteColours.enumerated()), id: \.offset) { _, colour in
                    Capsule().fill(colour).frame(width: 22, height: 6)
                        .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
                }
            }
        }
        .padding(14)
    }

    private var badges: some View {
        VStack {
            HStack(spacing: 5) {
                if wearing { badge("WEARING", symbol: "checkmark") }
                if theme.shader?.isEmpty == false { badge("LIVE", symbol: "dot.radiowaves.left.and.right") }
                if theme.fromWallpaper { badge("FROM YOUR WALLPAPER", symbol: "eyedropper.halffull") }
                Spacer()
                if variants > 1 { badge("\(variants) VARIANTS", symbol: "square.stack") }
            }
            Spacer()
        }
        .padding(10)
    }

    private func badge(_ text: String, symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 8, weight: .bold))
            Text(text).font(.custom(font, size: 9).weight(.bold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(.black.opacity(0.5), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.6))
    }
}

/// What a theme looks like on a desktop: a bar along the top and a terminal
/// window, drawn in its colours over its wallpaper.
struct ThemeSpecimen: View {
    let theme: ThemeDefinition
    let font: String
    let size: CGSize

    private var glass: Color {
        guard let hex = theme.background, let rgba = RGBA(hex: hex) else { return theme.groundColour.opacity(0.8) }
        return rgba.color.opacity(max(rgba.a, 0.55))
    }

    var body: some View {
        ZStack(alignment: .top) {
            bar
                .padding(.top, 8)
                .padding(.horizontal, 12)
            terminal
                .frame(width: min(size.width * 0.5, 760), height: min(size.height * 0.36, 360))
                .position(x: size.width / 2, y: size.height * 0.42)
            caption
                .position(x: size.width / 2, y: size.height - 90)
        }
        .frame(width: size.width, height: size.height)
    }

    private var bar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 7) {
                ForEach(1...5, id: \.self) { n in
                    Text("\(n)")
                        .font(.custom(font, size: 12).weight(n == 2 ? .bold : .regular))
                        .foregroundColor(n == 2 ? theme.accentColour : theme.dimColour)
                }
            }
            Text("›").foregroundColor(theme.dimColour)
            Text("kitty").foregroundColor(theme.foregroundColour)
            Image(systemName: "music.note").foregroundColor(theme.highlightColour)
            Text("Tanger — Xenomorph").foregroundColor(theme.foregroundColour.opacity(0.85))
            Spacer()
            Image(systemName: "wifi").foregroundColor(theme.accentColour)
            Text("82%").foregroundColor(theme.foregroundColour)
            Image(systemName: "clock").foregroundColor(theme.midColour)
            Text("Wed 8:12 PM").foregroundColor(theme.foregroundColour)
        }
        .font(.custom(font, size: 12))
        .padding(.horizontal, 16)
        .frame(height: 30)
        .background(Capsule().fill(glass))
        .overlay(Capsule().strokeBorder(theme.accentColour.opacity(0.35), lineWidth: 1))
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var terminal: some View {
        let a = theme.accentColour, h = theme.highlightColour, mid = theme.midColour
        let fg = theme.foregroundColour, dim = theme.dimColour
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: 10, height: 10)
                Circle().fill(Color(red: 1, green: 0.74, blue: 0.18)).frame(width: 10, height: 10)
                Circle().fill(Color(red: 0.16, green: 0.8, blue: 0.25)).frame(width: 10, height: 10)
                Spacer()
                Text("kitty — ~/projects/deck").font(.custom(font, size: 11)).foregroundColor(dim)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            VStack(alignment: .leading, spacing: 5) {
                line([("~/projects/deck", a), ("  main ", h), ("✓", mid)])
                line([("❯ ", mid), ("cargo run --release", fg)])
                line([("   Compiling ", h), ("deck v0.3.0", fg), (" (~/projects/deck)", dim)])
                line([("    Finished ", h), ("release", fg), (" in 2.41s", dim)])
                line([("", fg)])
                line([("fn ", a), ("deal", h), ("(hand: &", fg), ("mut ", a), ("Hand", mid), (") {", fg)])
                line([("    // the middle card, big", dim)])
                line([("    let ", a), ("theme ", fg), ("= ", dim), ("\"\(theme.name)\"", mid), (";", fg)])
                line([("    hand.", fg), ("fan", h), ("(", fg), ("7", mid), (", ", fg), ("0.11", mid), (");", fg)])
                line([("}", fg)])
                line([("", fg)])
                line([("❯ ", mid), ("█", a)])
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
            Spacer(minLength: 0)
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(glass))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(LinearGradient(colors: [a, h], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.45), radius: 30, y: 16)
    }

    private func line(_ parts: [(String, Color)]) -> some View {
        parts.reduce(Text("")) { text, part in text + Text(part.0).foregroundColor(part.1) }
            .font(.custom(font, size: 13))
    }

    private var caption: some View {
        VStack(spacing: 4) {
            Text(theme.name).font(.custom(font, size: 16).weight(.semibold)).foregroundColor(theme.accentColour)
            Text(theme.kindLabel).font(.custom(font, size: 11)).foregroundColor(.white.opacity(0.7))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
