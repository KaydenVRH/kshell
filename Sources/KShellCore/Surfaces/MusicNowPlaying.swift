import AppKit
import CoreImage
import SwiftUI

/// Artwork, decoded once, and the colour each cover is tinted by.
///
/// The music panel draws a cover several times over — the hero, the ambient
/// glow behind it, every row — and re-reading it from disk in `body` is what
/// made long lists hitch. The tint is the cover's most vivid colour, which the
/// now-playing card takes as its accent, so the player re-colours itself to
/// whatever is playing.
final class ArtworkCache {
    static let shared = ArtworkCache()

    private var images: [String: NSImage] = [:]
    private var thumbs: [String: NSImage] = [:]
    private var glows: [String: NSImage] = [:]
    private var tints: [String: NSColor] = [:]
    private var order: [String] = []
    private let limit = 160

    func image(_ path: String?) -> NSImage? {
        guard let path else { return nil }
        if let cached = images[path] { return cached }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        remember(path)
        images[path] = image
        return image
    }

    /// A tiny copy for the ambient glow: blurring 64 px costs nothing, and once
    /// it is stretched over the card nobody can tell.
    func thumbnail(_ path: String?) -> NSImage? {
        guard let path else { return nil }
        if let cached = thumbs[path] { return cached }
        guard let image = image(path) else { return nil }
        let size = NSSize(width: 48, height: 48)
        let thumb = NSImage(size: size)
        thumb.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .medium
        image.draw(in: NSRect(origin: .zero, size: size))
        thumb.unlockFocus()
        thumbs[path] = thumb
        return thumb
    }

    /// The ambient glow, blurred and saturated once: the card turns it every
    /// frame the song plays, and blurring it again each frame (as `.blur`
    /// after the turn made SwiftUI do) was most of what the open panel cost.
    /// Five pixels at 48 is the card's 46 points once stretched to 420.
    func glow(_ path: String?) -> NSImage? {
        guard let path else { return nil }
        if let cached = glows[path] { return cached }
        guard let thumb = thumbnail(path),
              let cg = thumb.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let source = CIImage(cgImage: cg)
        let blurred = source.clampedToExtent()
            .applyingGaussianBlur(sigma: 5)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.5])
            .cropped(to: source.extent)
        guard let out = Self.context.createCGImage(blurred, from: source.extent) else { return nil }
        let image = NSImage(cgImage: out, size: thumb.size)
        glows[path] = image
        return image
    }

    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    func tint(_ path: String?) -> NSColor? {
        guard let path else { return nil }
        if let cached = tints[path] { return cached }
        guard let image = image(path), let tint = Self.vividColour(of: image) else { return nil }
        tints[path] = tint
        return tint
    }

    private func remember(_ path: String) {
        order.append(path)
        guard order.count > limit else { return }
        let gone = order.removeFirst()
        images[gone] = nil
        thumbs[gone] = nil
        glows[gone] = nil
    }

    /// The cover's most vivid colour: pixels weighted by how saturated and how
    /// bright they are, so a grey border or a black background doesn't win, then
    /// lifted until it reads on the panel's glass.
    static func vividColour(of image: NSImage) -> NSColor? {
        let side = 24
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()

        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, total: CGFloat = 0
        for x in 0..<side {
            for y in 0..<side {
                guard let colour = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                colour.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
                let weight = pow(s, 2) * b * a + 0.002
                red += colour.redComponent * weight
                green += colour.greenComponent * weight
                blue += colour.blueComponent * weight
                total += weight
            }
        }
        guard total > 0 else { return nil }
        let mean = NSColor(deviceRed: red / total, green: green / total, blue: blue / total, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        mean.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // A nearly grey cover keeps a soft grey; anything coloured gets pushed
        // to a lively, legible version of itself.
        let saturation = s < 0.12 ? s : min(1, max(s * 1.35, 0.45))
        return NSColor(deviceHue: h, saturation: saturation, brightness: max(b, 0.78), alpha: 1)
    }
}

/// Whether text on `colour` should be dark.
private func prefersDarkText(on colour: NSColor) -> Bool {
    guard let rgb = colour.usingColorSpace(.deviceRGB) else { return true }
    let luma = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
    return luma > 0.6
}

// MARK: - the card

/// The left column of the music panel: what is playing, big, and everything
/// you do to it.
///
/// It takes its colour from the cover, glows with it, and moves with the music:
/// the cover breathes on the bass, a spectrum ripples under the controls, and
/// the progress line is a wave that runs while the song plays and lies flat
/// when it is paused.
///
/// Arcane wears its own colours instead of the cover's, like the rest of its
/// menus: violet lines running into rose, a dark glass orb to play, italic
/// lettering, and a still violet glow behind the circle in place of the
/// turning, blurred cover (which redrew every frame).
struct NowPlayingCard: View {
    @ObservedObject var player: MusicPlayer
    let theme: Theme
    let bar: BarConfig

    private var fallbackAccent: Color { theme.accent?.color ?? .accentColor }
    private var foreground: Color { theme.foreground?.color ?? .white }
    private var dim: Color { (theme.dim ?? theme.foreground)?.color ?? .gray }
    private var path: String? { player.current?.artworkPath }
    private var arcane: Bool { Arcane.isArcane(theme) }
    private var tintColour: NSColor? { arcane ? theme.accent?.nsColor : ArtworkCache.shared.tint(path) }
    private var tint: Color { tintColour.map(Color.init(nsColor:)) ?? fallbackAccent }
    private var rose: Color { theme.highlight?.color ?? tint }
    /// Where a line or slider runs to: rose for Arcane, the tint otherwise.
    private var glow: Color? { arcane ? rose : nil }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if Hud.isHud(theme) {
                    HudCover(player: player, path: path, tint: tint)
                } else if Neon.isNeon(theme) {
                    NeonCover(player: player, path: path, magenta: theme.accent?.color ?? tint,
                              cyan: theme.highlight?.color ?? tint, yellow: theme.mid?.color ?? .yellow)
                } else if arcane {
                    ArcaneCover(player: player, path: path, tint: tint, rose: rose)
                } else if Eclipse.isEclipse(theme) {
                    EclipseCover(player: player, path: path, gold: theme.accent?.color ?? tint,
                                 silver: theme.highlight?.color ?? tint)
                } else if Abyss.isAbyss(theme) {
                    AbyssCover(player: player, path: path, teal: theme.accent?.color ?? tint,
                               jelly: theme.highlight?.color ?? tint)
                } else if let flagship = Flagship(theme: theme),
                          [.forge, .frost, .phosphor, .sakura, .tempest, .obsidian, .solitude, .dusk, .astral, .calm].contains(flagship) {
                    NewerFlagshipCover(flagship: flagship, player: player, path: path,
                                       accent: theme.accent?.color ?? tint, highlight: theme.highlight?.color ?? tint)
                } else {
                    ArtworkHero(player: player, path: path, tint: tint, dim: dim)
                }
            }
            .padding(.top, 20)
            titles
                .padding(.top, 18)
            WaveProgress(player: player, tint: tint, glow: glow, dim: dim, font: bar.fontFamily)
                .padding(.top, 12)
            transport
                .padding(.top, 8)
            SpectrumRibbon(spectrum: player.spectrum, tint: tint, heart: glow, playing: player.isPlaying)
                .frame(height: 26)
                .padding(.top, 12)
            VolumeSlider(player: player, tint: tint, glow: glow, dim: dim)
                .padding(.top, 10)
            Spacer(minLength: 8)
            upNext
                .padding(.bottom, 14)
        }
        .padding(.horizontal, 20)
        .frame(maxHeight: .infinity)
        .background {
            if arcane {
                ArcaneAmbient(violet: tint, rose: rose)
            } else {
                AmbientArt(path: path, tint: tint, playing: player.isPlaying)
            }
        }
        .clipped()
        .animation(.kLayout, value: path)
    }

    private var titles: some View {
        VStack(spacing: 3) {
            Text(player.playingTitle ?? "Nothing playing")
                .font(arcane ? .custom(bar.fontFamily, size: 17).italic() : .custom(bar.fontFamily, size: 16))
                .foregroundStyle(player.current == nil ? AnyShapeStyle(dim)
                    : arcane ? AnyShapeStyle(LinearGradient(colors: [foreground, rose], startPoint: .leading, endPoint: .trailing))
                    : AnyShapeStyle(foreground))
                .shadow(color: arcane ? tint.opacity(0.8) : .clear, radius: 8)
                .lineLimit(1)
                .id("title-\(player.current?.path ?? "")-\(player.chapterIndex ?? -1)")
                .transition(.blurSwap)
            Text(arcane && player.current != nil ? "✦ " + subtitle : subtitle)
                .font(arcane ? .custom(bar.fontFamily, size: 11.5).italic() : .custom(bar.fontFamily, size: 11.5))
                .foregroundColor(player.current == nil ? dim.opacity(0.7) : arcane ? foreground.opacity(0.6) : tint)
                .lineLimit(1)
                .id("artist-\(player.current?.path ?? "")")
                .transition(.blurSwap)
            if let at = player.chapterIndex, player.chapters.count > 1 {
                // which song of the album, as dots when they fit
                HStack(spacing: 6) {
                    if player.chapters.count <= 14 {
                        HStack(spacing: 3) {
                            ForEach(0..<player.chapters.count, id: \.self) { i in
                                Capsule()
                                    .fill(i == at ? tint : dim.opacity(i < at ? 0.55 : 0.25))
                                    .frame(width: i == at ? 12 : 4, height: 4)
                            }
                        }
                    }
                    Text("SONG \(at + 1) OF \(player.chapters.count)")
                        .font(.system(size: 8.5, weight: .bold))
                        .tracking(1.1)
                        .foregroundColor(dim)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .padding(.top, 5)
                .animation(.kBouncy, value: at)
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.kBouncy, value: player.current?.path)
        .animation(.kBouncy, value: player.chapterIndex)
    }

    private var subtitle: String {
        guard let track = player.current else { return "Pick a song and press ⏎" }
        // inside a full album: the album is the track itself
        if player.chapter != nil { return "\(track.displayArtist) · \(track.displayTitle)" }
        return track.album.isEmpty ? track.displayArtist : "\(track.displayArtist) · \(track.album)"
    }

    private var transport: some View {
        HStack(spacing: 0) {
            ToggleGlyph(symbol: "shuffle", on: player.shuffle, tint: tint, dim: dim) {
                player.toggleShuffle()
            }
            .help(player.shuffle ? "shuffle on" : "shuffle off")
            Spacer(minLength: 0)
            SkipButton(symbol: "backward.fill", colour: arcane ? tint : foreground, glow: arcane) { player.previous() }
                .disabled(!player.hasTrack)
            Spacer(minLength: 0)
            PlayButton(playing: player.isPlaying, tint: tint, tintColour: tintColour,
                       hud: Hud.isHud(theme), arcane: arcane, rose: rose,
                       neon: Neon.isNeon(theme), eclipse: Eclipse.isEclipse(theme),
                       abyss: Abyss.isAbyss(theme), flagship: Flagship(theme: theme)) { player.toggle() }
            Spacer(minLength: 0)
            SkipButton(symbol: "forward.fill", colour: arcane ? tint : foreground, glow: arcane) { player.next() }
                .disabled(!player.hasTrack)
            Spacer(minLength: 0)
            ToggleGlyph(
                symbol: player.repeatMode.symbol,
                on: player.repeatMode != .off,
                tint: tint,
                dim: dim
            ) { player.cycleRepeat() }
            .help(player.repeatMode.label)
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var upNext: some View {
        if let song = player.nextChapter {
            Button { player.next() } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6).fill(tint.opacity(0.14))
                        Text("\((player.chapterIndex ?? 0) + 2)")
                            .font(.custom(bar.fontFamily, size: 12).weight(.semibold))
                            .foregroundColor(tint)
                            .monospacedDigit()
                    }
                    .frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(arcane ? "✦ next song" : "NEXT SONG")
                            .font(arcane ? .custom(bar.fontFamily, size: 9.5).italic() : .system(size: 8.5, weight: .bold))
                            .tracking(arcane ? 0.4 : 1.2)
                            .foregroundColor(arcane ? rose.opacity(0.85) : tint.opacity(0.9))
                        Text(song.title)
                            .font(.custom(bar.fontFamily, size: 11))
                            .foregroundColor(foreground.opacity(0.85))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(MusicTrack.clock(song.length))
                        .font(.custom(bar.fontFamily, size: 10))
                        .foregroundColor(dim)
                        .monospacedDigit()
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 11).fill(Color.white.opacity(0.05)))
                .contentShape(Rectangle())
            }
            .pressBounce()
            .id("song-\(song.start)")
            .transition(.asymmetric(
                insertion: .move(edge: .bottom).combined(with: .opacity),
                removal: .move(edge: .top).combined(with: .opacity)
            ))
        } else if let next = player.upNext {
            Button { player.next() } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06))
                        if let image = ArtworkCache.shared.image(next.artworkPath) {
                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        } else {
                            Image(systemName: "music.note").font(.system(size: 10)).foregroundColor(dim)
                        }
                    }
                    .frame(width: 30, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(arcane ? "✦ up next" : "UP NEXT")
                            .font(arcane ? .custom(bar.fontFamily, size: 9.5).italic() : .system(size: 8.5, weight: .bold))
                            .tracking(arcane ? 0.4 : 1.2)
                            .foregroundColor(arcane ? rose.opacity(0.85) : tint.opacity(0.9))
                        Text(next.displayTitle)
                            .font(.custom(bar.fontFamily, size: 11))
                            .foregroundColor(foreground.opacity(0.85))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(dim)
                }
                .padding(8)
                .background {
                    if arcane {
                        // like an Arcane launcher's tile
                        RoundedRectangle(cornerRadius: 11)
                            .fill(LinearGradient(colors: [tint.opacity(0.16), rose.opacity(0.06)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(tint.opacity(0.35), lineWidth: 0.8))
                    } else {
                        RoundedRectangle(cornerRadius: 11).fill(Color.white.opacity(0.05))
                    }
                }
                .contentShape(Rectangle())
            }
            .pressBounce()
            .id(next.path)
            .transition(.asymmetric(
                insertion: .move(edge: .bottom).combined(with: .opacity),
                removal: .move(edge: .top).combined(with: .opacity)
            ))
        }
    }
}

// MARK: - artwork

/// The cover, big. A new song swings in like a card being dealt, the old one
/// swings out the other way, and while music plays the cover swells on the bass
/// and glows in its own colour.
private struct ArtworkHero: View {
    @ObservedObject var player: MusicPlayer
    let path: String?
    let tint: Color
    let dim: Color

    var body: some View {
        BeatPulse(spectrum: player.spectrum, playing: player.isPlaying, tint: tint) {
            ZStack {
                cover
                    .id(path ?? "none")
                    .transition(.asymmetric(
                        insertion: .modifier(active: DealEffect(amount: 1), identity: DealEffect(amount: 0)),
                        removal: .modifier(active: DealEffect(amount: -1), identity: DealEffect(amount: 0))
                    ))
            }
            .frame(width: 196, height: 196)
        }
        .scaleEffect(player.isPlaying || !player.hasTrack ? 1 : 0.9)
        .saturation(player.isPlaying || !player.hasTrack ? 1 : 0.7)
        .animation(.kBouncy, value: player.isPlaying)
        .animation(.kBouncy, value: path)
    }

    @ViewBuilder
    private var cover: some View {
        if let image = ArtworkCache.shared.image(path) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: 196, height: 196)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(
                    colors: [tint.opacity(0.45), tint.opacity(0.12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .overlay(
                    Image(systemName: "music.note")
                        .font(.system(size: 54, weight: .light))
                        .foregroundColor(.white.opacity(0.75))
                )
        }
    }
}

/// A card being dealt: `amount` 1 is arriving from the right, -1 leaving to the
/// left, 0 resting.
private struct DealEffect: ViewModifier {
    let amount: CGFloat

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(Double(amount) * -48), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .rotationEffect(.degrees(Double(amount) * 8))
            .offset(x: amount * 120, y: abs(amount) * 14)
            .scaleEffect(1 - abs(amount) * 0.3)
            .blur(radius: abs(amount) * 10)
            .opacity(1 - Double(abs(amount)))
    }
}

/// Swells its content on the bass and lights a glow under it.
///
/// Its own view, so the 80-odd spectrum updates a second redraw only this
/// wrapper — the cover inside is unchanged and SwiftUI leaves it alone.
private struct BeatPulse<Content: View>: View {
    @ObservedObject var spectrum: AudioSpectrum
    let playing: Bool
    let tint: Color
    @ViewBuilder let content: Content

    private var bass: CGFloat {
        let bands = spectrum.bands
        guard playing, !bands.isEmpty else { return 0 }
        let low = bands.prefix(max(2, bands.count / 10))
        return CGFloat(low.reduce(0, +) / Float(low.count))
    }

    var body: some View {
        let level = min(1, bass * 1.15)
        content
            .scaleEffect(1 + level * 0.045)
            .shadow(color: tint.opacity(0.28 + level * 0.4), radius: 16 + level * 22, y: 8)
            .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
            .animation(.spring(response: 0.16, dampingFraction: 0.55), value: level)
    }
}

/// The cover again, tiny and blurred to a glow that fills the card and turns
/// slowly while the song plays.
struct AmbientArt: View {
    let path: String?
    let tint: Color
    let playing: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                tint.opacity(0.10)
                // already blurred (see `ArtworkCache.glow`): each frame only
                // turns and breathes a finished picture
                if let glow = ArtworkCache.shared.glow(path) {
                    Image(nsImage: glow)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 420, height: 420)
                        .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 360) * 7))
                        .scaleEffect(1.25 + 0.08 * sin(t * 0.5))
                        .opacity(0.42)
                        .id(path)
                        .transition(.opacity)
                }
            }
            // Fade the glow out before the bottom edge: that edge meets the
            // frame, whose fillets are plain glass, so anything still painted
            // there shows as a seam at the curves.
            .mask(LinearGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.45),
                    .init(color: .clear, location: 0.92),
                ],
                startPoint: .top,
                endPoint: .bottom
            ))
        }
        .animation(.easeInOut(duration: 0.8), value: path)
    }
}

/// Arcane's card background: the circle's light spilling down the card, violet
/// with a breath of rose. Still — the cover-wash it replaces re-blurred a
/// turning image every frame the song played.
private struct ArcaneAmbient: View {
    let violet: Color
    let rose: Color

    var body: some View {
        ZStack {
            violet.opacity(0.05)
            RadialGradient(colors: [violet.opacity(0.26), violet.opacity(0.08), .clear],
                           center: UnitPoint(x: 0.5, y: 0.2), startRadius: 20, endRadius: 260)
            RadialGradient(colors: [rose.opacity(0.10), .clear],
                           center: UnitPoint(x: 0.5, y: 0.62), startRadius: 0, endRadius: 170)
        }
        .mask(LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.45),
                .init(color: .clear, location: 0.92),
            ],
            startPoint: .top,
            endPoint: .bottom
        ))
    }
}

// MARK: - progress

/// The progress line: a running wave over the part already played, a flat line
/// over what is left, and a handle between them that can be dragged to scrub.
/// Pausing lets the wave settle flat; playing whips it back up.
private struct WaveProgress: View {
    @ObservedObject var player: MusicPlayer
    let tint: Color
    /// What the wave runs into at its head (Arcane's rose); the tint if nil.
    var glow: Color? = nil
    let dim: Color
    let font: String

    @State private var scrub: Double?
    @State private var hovering = false
    /// Where the pointer is along the wave, 0…1, while it's over it.
    @State private var pointer: Double?

    /// The song the pointer (or a drag) is over, inside a full album.
    private var songUnderPointer: MusicChapter? {
        guard let at = scrub ?? pointer, player.duration > 0 else { return nil }
        let index = MusicChapter.index(in: player.chapters, at: at * player.duration)
        return index.map { player.chapters[$0] }
    }

    var body: some View {
        VStack(spacing: 4) {
            // What moves every frame is only the wave's ripple and the head;
            // the rest of the line (and an album's song marks) follows the
            // player's own twice-a-second position, outside the timeline, so
            // each frame redraws two shapes rather than the whole line.
            GeometryReader { geo in
                let width = geo.size.width
                let settled = scrub ?? (player.duration > 0 ? min(1, max(0, player.position / player.duration)) : 0)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(dim.opacity(0.25))
                        .frame(width: max(0, width - width * settled - 6), height: 3)
                        .offset(x: width * settled + 6)
                    // where each song of a full album starts
                    if player.duration > 0 {
                        ForEach(Array(player.chapters.dropFirst().enumerated()), id: \.offset) { _, song in
                            let at = song.start / player.duration
                            Circle()
                                .fill(at <= settled ? (glow ?? tint) : dim.opacity(0.55))
                                .frame(width: 4, height: 4)
                                .shadow(color: at <= settled ? tint.opacity(0.6) : .clear, radius: 2)
                                .offset(x: width * at - 2)
                        }
                    }
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !player.isPlaying || scrub != nil)) { context in
                        let phase = context.date.timeIntervalSinceReferenceDate * 7
                        let fraction = scrub ?? liveFraction
                        let x = width * fraction
                        ZStack(alignment: .leading) {
                            Wave(progress: fraction, amplitude: player.isPlaying && scrub == nil ? 3.2 : 0, phase: phase)
                                .stroke(LinearGradient(colors: [tint, glow ?? tint],
                                                       startPoint: .leading, endPoint: UnitPoint(x: max(0.01, fraction), y: 0.5)),
                                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .shadow(color: glow == nil ? .clear : tint.opacity(0.7), radius: 4)
                                .animation(.kBouncy, value: player.isPlaying)
                                .animation(.kBouncy, value: scrub == nil)
                            Capsule()
                                .fill(glow ?? tint)
                                .frame(width: scrub != nil ? 7 : (hovering ? 5 : 4), height: scrub != nil ? 22 : (hovering ? 18 : 14))
                                .shadow(color: (glow ?? tint).opacity(0.6), radius: scrub != nil ? 8 : 3)
                                .offset(x: x - 2)
                                .animation(.kHover, value: hovering)
                                .animation(.kHover, value: scrub != nil)
                        }
                        .frame(width: width, height: geo.size.height, alignment: .leading)
                    }
                }
                .frame(height: geo.size.height)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        pointer = player.chapters.isEmpty ? nil : min(1, max(0, location.x / max(width, 1)))
                    case .ended:
                        pointer = nil
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            scrub = min(1, max(0, value.location.x / max(width, 1)))
                        }
                        .onEnded { value in
                            player.seek(toFraction: value.location.x / max(width, 1))
                            scrub = nil
                        }
                )
            }
            .frame(height: 24)
            .onHover { hovering = $0 }

            HStack {
                Text(MusicTrack.clock(scrub.map { $0 * player.duration } ?? player.position))
                Spacer()
                if let song = songUnderPointer {
                    Text(song.title)
                        .lineLimit(1)
                        .foregroundColor(tint)
                        .transition(.opacity)
                    Spacer()
                }
                Text("-" + MusicTrack.clock(max(0, player.duration - (scrub.map { $0 * player.duration } ?? player.position))))
            }
            .font(.custom(font, size: 10))
            .foregroundColor(scrub != nil ? tint : dim)
            .monospacedDigit()
        }
    }

    private var liveFraction: Double {
        guard player.duration > 0 else { return 0 }
        return min(1, max(0, player.livePosition() / player.duration))
    }
}

/// A sine wave from the left edge to `progress`, tapering in at the start so it
/// grows out of the line rather than starting mid-swing.
struct Wave: Shape {
    var progress: Double
    var amplitude: CGFloat
    var phase: Double

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(progress, amplitude) }
        set {
            progress = newValue.first
            amplitude = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let end = rect.width * progress
        let mid = rect.midY
        let wavelength: CGFloat = 26
        path.move(to: CGPoint(x: 0, y: mid))
        guard end > 1 else { return path }
        var x: CGFloat = 0
        while x <= end {
            let taper = min(1, x / 18, (end - x) / 10)
            let y = mid + sin(x / wavelength * 2 * .pi - phase) * amplitude * max(0, taper)
            path.addLine(to: CGPoint(x: x, y: y))
            x += 1.5
        }
        path.addLine(to: CGPoint(x: end, y: mid))
        return path
    }
}

// MARK: - controls

/// The big play button: a squircle that rounds into a circle while it plays,
/// with the glyph morphing between play and pause.
struct PlayButton: View {
    let playing: Bool
    let tint: Color
    let tintColour: NSColor?
    /// Stark: a hexagon in a turning ring.
    var hud = false
    /// Arcane: a dark glass orb lit violet from within, a rose halo round it.
    var arcane = false
    var rose: Color = .pink
    /// Neon: a slanted magenta block with a cyan echo.
    var neon = false
    /// Eclipse: the moon's dark face, its corona blazing while it plays.
    var eclipse = false
    /// Abyss: a glowing bubble that pings while it plays.
    var abyss = false
    /// The newer flagships (Forge, Frost, Phosphor, Sakura, Tempest,
    /// Obsidian, Solitude) say
    /// which they are here; the older ones have their own flags above.
    var flagship: Flagship?
    let action: () -> Void

    /// Which of the newer flagships, if one is on.
    private var newer: Flagship? {
        guard let flagship, [.forge, .frost, .phosphor, .sakura, .tempest, .obsidian, .solitude, .dusk, .astral, .calm].contains(flagship)
        else { return nil }
        return flagship
    }

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if let newer {
                    NewerFlagshipPlayFace(flagship: newer, playing: playing, hovering: hovering, tint: tint)
                } else if neon {
                    SlantShape(slant: 10)
                        .stroke(Color(nsColor: Neon.cyan), lineWidth: 1.4)
                        .frame(width: 66, height: 48)
                        .offset(x: 3, y: -2.5)
                    SlantShape(slant: 10)
                        .fill(tint)
                        .shadow(color: tint.opacity(hovering ? 1 : 0.7), radius: hovering ? 16 : 10)
                        .frame(width: 66, height: 48)
                } else if eclipse {
                    CoronaGlow(radius: 29)
                        .opacity(playing ? 1 : 0.35)
                        .scaleEffect(hovering ? 1.08 : 1)
                    Circle()
                        .fill(Color(nsColor: Eclipse.night))
                        .overlay(Circle().stroke(tint.opacity(playing ? 0.9 : 0.5), lineWidth: 1.2))
                        .shadow(color: tint.opacity(hovering ? 0.9 : 0.5), radius: hovering ? 14 : 8)
                        .frame(width: 56, height: 56)
                } else if abyss {
                    if playing {
                        SonarPing(colour: tint, period: 2.4)
                            .frame(width: 62, height: 62)
                    }
                    AbyssBubble(tint: tint, lit: true)
                        .frame(width: 56, height: 56)
                        .shadow(color: tint.opacity(hovering ? 1 : 0.7), radius: hovering ? 18 : 11)
                } else if arcane {
                    Circle()
                        .stroke(rose.opacity(playing ? 0.5 : 0.2), lineWidth: 1)
                        .frame(width: 70, height: 70)
                        .scaleEffect(playing ? 1.06 : 0.95)
                    Circle()
                        .fill(RadialGradient(colors: [tint.opacity(0.55), tint.opacity(0.22), tint.opacity(0.1)],
                                             center: UnitPoint(x: 0.5, y: 0.35), startRadius: 2, endRadius: 36))
                        .overlay(Circle().stroke(LinearGradient(colors: [rose, tint], startPoint: .top, endPoint: .bottom),
                                                 lineWidth: 1.2))
                        .shadow(color: tint.opacity(hovering ? 1 : 0.7), radius: hovering ? 18 : 10)
                        .frame(width: 56, height: 56)
                } else if hud {
                    SpinningRing(colour: tint.opacity(playing ? 0.8 : 0.3), dash: [3, 4], width: 1.2, period: playing ? 3 : 12)
                        .frame(width: 66, height: 66)
                    HexagonShape()
                        .fill(tint.opacity(playing ? 0.9 : 0.25))
                        .overlay(HexagonShape().stroke(tint, lineWidth: 1.5))
                        .shadow(color: tint.opacity(hovering ? 0.9 : 0.6), radius: hovering ? 14 : 8)
                        .frame(width: 58, height: 50)
                } else {
                    RoundedRectangle(cornerRadius: playing ? 28 : 16, style: .continuous)
                        .fill(tint)
                        .shadow(color: tint.opacity(hovering ? 0.7 : 0.45), radius: hovering ? 16 : 10, y: 4)
                }
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(newer.map { NewerFlagshipPlayFace.glyph(for: $0, playing: playing, tint: tint) }
                                     ?? (hud && !playing || eclipse ? tint
                                     : abyss || arcane ? .white
                                     : (tintColour.map(prefersDarkText) ?? true ? .black.opacity(0.82) : .white)))
                    .contentTransition(.symbolEffect(.replace.downUp))
                    .offset(x: playing ? 0 : 1.5)
            }
            .frame(width: playing || arcane || neon || eclipse || abyss || newer != nil ? 56 : 62, height: 56)
            .contentShape(Rectangle())
        }
        .pressBounce()
        .scaleEffect(hovering ? 1.06 : 1)
        .rotationEffect(.degrees(playing || hud || arcane || neon || eclipse || abyss || newer != nil ? 0 : -6))
        .onHover { hovering = $0 }
        .animation(.kBouncy, value: playing)
        .animation(.kHover, value: hovering)
    }
}

/// Previous / next: the glyph kicks in the direction it skips when pressed.
struct SkipButton: View {
    let symbol: String
    let colour: Color
    /// Lit in its own colour (Arcane's glyphs glow, like its launchers' icons).
    var glow = false
    let action: () -> Void

    @State private var kicks = 0
    @State private var hovering = false

    var body: some View {
        Button {
            kicks += 1
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundColor(colour.opacity(hovering ? 1 : 0.8))
                .shadow(color: glow ? colour.opacity(hovering ? 0.9 : 0.5) : .clear, radius: 5)
                .symbolEffect(.bounce.down, value: kicks)
                .frame(width: 36, height: 36)
                .background(Circle().fill((glow ? colour : Color.white).opacity(hovering ? (glow ? 0.14 : 0.1) : 0)))
                .contentShape(Circle())
        }
        .pressBounce()
        .onHover { hovering = $0 }
        .animation(.kHover, value: hovering)
    }
}

/// Shuffle and repeat: dim when off, tinted with a dot under them when on.
private struct ToggleGlyph: View {
    let symbol: String
    let on: Bool
    let tint: Color
    let dim: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(on ? tint : dim.opacity(0.55))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: on)
                Circle()
                    .fill(tint)
                    .frame(width: 4, height: 4)
                    .scaleEffect(on ? 1 : 0.01)
                    .opacity(on ? 1 : 0)
            }
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
        }
        .pressBounce()
        .animation(.kBouncy, value: on)
        .animation(.kBouncy, value: symbol)
    }
}

/// A slim volume line with a speaker that fills its waves as it gets louder.
private struct VolumeSlider: View {
    @ObservedObject var player: MusicPlayer
    let tint: Color
    /// What the fill runs into (Arcane's rose); the tint if nil.
    var glow: Color? = nil
    let dim: Color

    @State private var dragging = false
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: player.volume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                  variableValue: player.volume)
                .font(.system(size: 11))
                .foregroundColor(dim)
                .frame(width: 18)
                .contentTransition(.symbolEffect(.replace))
                .onTapGesture { player.volume = player.volume > 0 ? 0 : 0.6 }
            GeometryReader { geo in
                let thick: CGFloat = dragging || hovering ? 7 : 4
                ZStack(alignment: .leading) {
                    Capsule().fill(dim.opacity(0.22))
                    Capsule()
                        .fill(LinearGradient(colors: [tint.opacity(0.6), glow ?? tint], startPoint: .leading, endPoint: .trailing))
                        .shadow(color: glow == nil ? .clear : tint.opacity(0.6), radius: 4)
                        .frame(width: max(thick, geo.size.width * player.volume))
                }
                .frame(height: thick)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragging = true
                            player.volume = min(1, max(0, value.location.x / max(geo.size.width, 1)))
                        }
                        .onEnded { _ in dragging = false }
                )
                .animation(.kHover, value: thick)
            }
            .frame(height: 16)
            .onHover { hovering = $0 }
            Text("\(Int((player.volume * 100).rounded()))")
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundColor(dragging ? tint : dim)
                .frame(width: 22, alignment: .trailing)
        }
    }
}

// MARK: - spectrum

/// A mirrored ribbon of the song's spectrum: bass in the middle, highs at the
/// edges, each bar rounded and fading from the cover's colour. It sinks to a
/// dotted line while nothing plays.
private struct SpectrumRibbon: View {
    @ObservedObject var spectrum: AudioSpectrum
    let tint: Color
    /// The colour of the middle bars, fading out to the tint at the edges
    /// (Arcane's rose heart); all tint if nil.
    var heart: Color? = nil
    let playing: Bool

    private let half = 22

    var body: some View {
        Canvas { context, size in
            let bands = spectrum.bands
            let count = half * 2
            let slot = size.width / CGFloat(count)
            let barWidth = max(2, slot * 0.56)
            for i in 0..<count {
                // Mirror: the middle two bars are the lowest band.
                let distance = i < half ? half - 1 - i : i - half
                let value: CGFloat
                if playing, !bands.isEmpty {
                    // Use the lower two-thirds of the spectrum: the top is mostly
                    // air and would leave the edges dead.
                    let at = min(bands.count - 1, distance * (bands.count * 2 / 3) / half)
                    value = CGFloat(bands[at])
                } else {
                    value = 0
                }
                let height = max(barWidth, value * size.height)
                let rect = CGRect(
                    x: CGFloat(i) * slot + (slot - barWidth) / 2,
                    y: (size.height - height) / 2,
                    width: barWidth,
                    height: height
                )
                let fade = 1 - Double(distance) / Double(half) * 0.65
                let colour = heart.map { distance < half / 4 ? $0 : tint } ?? tint
                context.fill(
                    Path(roundedRect: rect, cornerRadius: barWidth / 2),
                    with: .color(colour.opacity((playing ? 0.85 : 0.3) * fade))
                )
            }
        }
    }
}

// MARK: - transitions

extension AnyTransition {
    /// Text swapping through a blur, rising in and falling away.
    static var blurSwap: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: BlurSwap(amount: 1), identity: BlurSwap(amount: 0)),
            removal: .modifier(active: BlurSwap(amount: -1), identity: BlurSwap(amount: 0))
        )
    }
}

private struct BlurSwap: ViewModifier {
    let amount: CGFloat

    func body(content: Content) -> some View {
        content
            .blur(radius: abs(amount) * 8)
            .offset(y: amount * 10)
            .scaleEffect(1 - abs(amount) * 0.08)
            .opacity(1 - Double(abs(amount)))
    }
}

/// A wave progress line for anything with a progress and a playing state — the
/// media island's, where the music panel's own is bound to the player.
struct WaveLine: View {
    let progress: Double
    let playing: Bool
    let tint: Color
    let dim: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate * 7
            GeometryReader { geo in
                let x = geo.size.width * min(1, max(0, progress))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(dim.opacity(0.25))
                        .frame(width: max(0, geo.size.width - x - 6), height: 3)
                        .offset(x: x + 6)
                    Wave(progress: min(1, max(0, progress)), amplitude: playing ? 3 : 0, phase: phase)
                        .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .animation(.kBouncy, value: playing)
                    Capsule()
                        .fill(tint)
                        .frame(width: 4, height: 14)
                        .shadow(color: tint.opacity(0.6), radius: 3)
                        .offset(x: x - 2)
                }
                .frame(height: geo.size.height)
            }
        }
        .frame(height: 18)
    }
}

// MARK: - the HUD cover

/// Stark: the cover as a disc at the heart of a projection. Two dashed rings
/// turn around it in opposite directions, a ring of spectrum bars flares out
/// from it with the music, and four brackets lock on to it.
private struct HudCover: View {
    @ObservedObject var player: MusicPlayer
    let path: String?
    let tint: Color

    var body: some View {
        ZStack {
            RadialSpectrum(spectrum: player.spectrum, tint: tint, playing: player.isPlaying, inner: 84)
                .frame(width: 236, height: 236)
            SpinningRing(colour: tint.opacity(0.75), dash: [2, 4], width: 2, period: player.isPlaying ? 9 : 30)
                .frame(width: 186, height: 186)
            SpinningRing(colour: tint.opacity(0.45), dash: [40, 14], width: 1, period: player.isPlaying ? 14 : 40, clockwise: false)
                .frame(width: 204, height: 204)
            BracketShape(arm: 16)
                .stroke(tint, lineWidth: 1.6)
                .shadow(color: tint, radius: 5)
                .frame(width: 214, height: 214)
            disc
                .id(path ?? "none")
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.2).combined(with: .opacity),
                    removal: .scale(scale: 1.4).combined(with: .opacity)
                ))
        }
        .frame(width: 236, height: 236)
        .padding(.vertical, -20)
        .saturation(player.isPlaying || !player.hasTrack ? 1 : 0.6)
        .animation(.kBouncy, value: path)
        .animation(.kBouncy, value: player.isPlaying)
    }

    private var disc: some View {
        ZStack {
            Circle().fill(tint.opacity(0.12))
            if let image = ArtworkCache.shared.image(path) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                HexagonShape()
                    .stroke(tint, lineWidth: 1.5)
                    .frame(width: 60, height: 52)
                Image(systemName: "music.note")
                    .font(.system(size: 24, weight: .light))
                    .foregroundColor(tint)
            }
        }
        .frame(width: 160, height: 160)
        .clipShape(Circle())
        .overlay(Circle().stroke(tint.opacity(0.8), lineWidth: 1.5))
        .shadow(color: tint.opacity(0.6), radius: 14)
    }
}

/// The spectrum as bars standing out from a circle, mirrored left and right
/// with the bass at the top.
private struct RadialSpectrum: View {
    @ObservedObject var spectrum: AudioSpectrum
    let tint: Color
    let playing: Bool
    let inner: CGFloat

    var body: some View {
        Canvas { context, size in
            let bands = spectrum.bands
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let count = 72
            let reach = min(size.width, size.height) / 2 - inner
            var path = Path()
            for index in 0..<count {
                let angle = Double(index) / Double(count) * 2 * .pi - .pi / 2
                let fold = index <= count / 2 ? index : count - index
                var value: CGFloat = 0
                if playing, !bands.isEmpty {
                    let at = min(bands.count - 1, fold * (bands.count * 2 / 3) / (count / 2))
                    value = CGFloat(bands[at])
                }
                let length = 3 + value * reach
                let from = CGPoint(x: centre.x + cos(angle) * inner, y: centre.y + sin(angle) * inner)
                let to = CGPoint(x: centre.x + cos(angle) * (inner + length), y: centre.y + sin(angle) * (inner + length))
                path.move(to: from)
                path.addLine(to: to)
            }
            context.stroke(path, with: .color(tint.opacity(playing ? 0.85 : 0.3)),
                           style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
    }
}

// MARK: - the Arcane cover

/// Arcane: the cover as a glowing disc at the centre of a magic circle, the
/// spectrum flaring round it as a soft aura, sparks orbiting it while it plays.
private struct ArcaneCover: View {
    @ObservedObject var player: MusicPlayer
    let path: String?
    let tint: Color
    let rose: Color

    var body: some View {
        ZStack {
            RadialSpectrum(spectrum: player.spectrum, tint: tint, playing: player.isPlaying, inner: 92)
                .frame(width: 236, height: 236)
                .opacity(0.8)
            MagicCircle(violet: tint, rose: rose, lineWidth: 1.2, period: player.isPlaying ? 16 : 40)
                .frame(width: 210, height: 210)
            ArcaneOrbit(violet: NSColor(tint), rose: NSColor(rose))
                .frame(width: 236, height: 236)
                .opacity(player.isPlaying ? 1 : 0.25)
            disc
                .id(path ?? "none")
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.1).combined(with: .opacity),
                    removal: .scale(scale: 1.3).combined(with: .opacity)
                ))
        }
        .frame(width: 236, height: 236)
        .padding(.vertical, -20)
        .animation(.kBouncy, value: path)
        .animation(.kBouncy, value: player.isPlaying)
    }

    private var disc: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [rose.opacity(0.5), tint.opacity(0.25)],
                                         center: .center, startRadius: 4, endRadius: 80))
            if let image = ArtworkCache.shared.image(path) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(LinearGradient(colors: [.white, rose], startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(width: 150, height: 150)
        .clipShape(Circle())
        .overlay(Circle().stroke(LinearGradient(colors: [rose, tint], startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
        .shadow(color: tint, radius: 16)
        .shadow(color: rose.opacity(0.5), radius: 30)
    }
}

/// Three sparks orbiting the Arcane cover at different speeds and heights.
/// Core Animation rather than SwiftUI's repeating rotation, which re-laid-out
/// the whole music panel on the main thread every frame.
private struct ArcaneOrbit: NSViewRepresentable {
    let violet: NSColor
    let rose: NSColor

    func makeNSView(context: Context) -> ArcaneOrbitView { ArcaneOrbitView() }

    func updateNSView(_ view: ArcaneOrbitView, context: Context) {
        view.configure(colours: [violet, rose, violet])
    }
}

final class ArcaneOrbitView: NSView {
    private var arms: [CALayer] = []
    private var colours: [NSColor] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(colours: [NSColor]) {
        guard colours != self.colours else { return }
        self.colours = colours
        rebuild()
    }

    private func rebuild() {
        arms.forEach { $0.removeFromSuperlayer() }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        arms = colours.enumerated().map { index, colour in
            // an arm the size of the view, turning about its centre, with the
            // spark near its top
            let arm = CALayer()
            let spark = CALayer()
            let image = TwinklesView.sparkle(colour.blended(withFraction: 0.65, of: .white) ?? colour, scale: scale)
            spark.contents = image
            spark.contentsScale = scale
            let size = CGFloat(image.width) / scale * (1 - CGFloat(index) * 0.12)
            spark.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            spark.name = "\(index)"
            arm.addSublayer(spark)

            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = (index == 1 ? 1 : -1) * 2 * Double.pi
            turn.duration = 4 + Double(index) * 1.7
            turn.repeatCount = .infinity
            // ~150 pt/s round the rim: too quick for the ambient 30 fps
            turn.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            arm.add(turn, forKey: "orbit")
            layer?.addSublayer(arm)
            return arm
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, arm) in arms.enumerated() {
            arm.bounds = bounds
            arm.position = CGPoint(x: bounds.midX, y: bounds.midY)
            // as before: 96, 88 and 80 points out from the centre
            let radius = 96 - CGFloat(index) * 8
            arm.sublayers?.first?.position = CGPoint(x: bounds.midX, y: bounds.midY + radius)
        }
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if !colours.isEmpty { rebuild() }
    }
}

// MARK: - the Eclipse cover

/// Eclipse: the cover is the moon at totality — a disc at the centre of a
/// corona that blazes and turns while it plays, the spectrum flaring round it
/// in gold, a planet on its orbit.
private struct EclipseCover: View {
    @ObservedObject var player: MusicPlayer
    let path: String?
    let gold: Color
    let silver: Color

    var body: some View {
        ZStack {
            RadialSpectrum(spectrum: player.spectrum, tint: gold, playing: player.isPlaying, inner: 92)
                .frame(width: 236, height: 236)
                .opacity(0.75)
            Spinning(period: player.isPlaying ? 60 : 240) {
                CoronaGlow(radius: 78)
            }
            .opacity(player.isPlaying ? 1 : 0.45)
            OrbitRing(colour: silver, planet: gold, period: player.isPlaying ? 7 : 30)
                .frame(width: 214, height: 214)
            disc
                .id(path ?? "none")
                .transition(.asymmetric(
                    insertion: .move(edge: .leading).combined(with: .opacity),
                    removal: .move(edge: .trailing).combined(with: .opacity)
                ))
        }
        .frame(width: 236, height: 236)
        .padding(.vertical, -20)
        .animation(.kBouncy, value: path)
        .animation(.easeInOut(duration: 0.8), value: player.isPlaying)
    }

    private var disc: some View {
        ZStack {
            Circle().fill(Color(nsColor: Eclipse.night))
            if let image = ArtworkCache.shared.image(path) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .opacity(player.isPlaying ? 1 : 0.55)
            } else {
                Image(systemName: "moon.stars")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(LinearGradient(colors: [silver, gold], startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(width: 150, height: 150)
        .clipShape(Circle())
        .overlay(Circle().stroke(silver.opacity(0.45), lineWidth: 1))
    }
}

// MARK: - the Abyss cover

/// Abyss: the cover inside a bubble deep in the water — the spectrum glowing
/// round it like a living thing, a sonar ping going out on each beat of the
/// playing, bubbles rising past.
private struct AbyssCover: View {
    @ObservedObject var player: MusicPlayer
    let path: String?
    let teal: Color
    let jelly: Color

    var body: some View {
        ZStack {
            RadialSpectrum(spectrum: player.spectrum, tint: teal, playing: player.isPlaying, inner: 90)
                .frame(width: 236, height: 236)
                .opacity(0.8)
            if player.isPlaying {
                SonarPing(colour: teal.opacity(0.7), period: 2.6)
                    .frame(width: 170, height: 170)
            }
            RisingBubbles(colours: [teal, jelly, .white], count: 7)
                .frame(width: 236, height: 236)
                .opacity(player.isPlaying ? 0.9 : 0.3)
            disc
                .id(path ?? "none")
                .transition(.asymmetric(
                    insertion: .offset(y: 40).combined(with: .opacity),
                    removal: .offset(y: -40).combined(with: .opacity)
                ))
        }
        .frame(width: 236, height: 236)
        .padding(.vertical, -20)
        .animation(.spring(response: 0.6, dampingFraction: 0.75), value: path)
    }

    private var disc: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [teal.opacity(0.35), Color(nsColor: Abyss.deep)],
                                         center: .center, startRadius: 4, endRadius: 80))
            if let image = ArtworkCache.shared.image(path) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "water.waves")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(LinearGradient(colors: [.white, teal], startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(width: 150, height: 150)
        .clipShape(Circle())
        .overlay(AbyssBubble(tint: teal, lit: false).frame(width: 152, height: 152))
        .shadow(color: teal.opacity(0.8), radius: 16)
        .shadow(color: jelly.opacity(0.4), radius: 30)
    }
}

// MARK: - the Neon cover

/// Neon: the cover in front of a synthwave sun, a grid underneath, and two
/// colour-fringe copies — cyan and magenta — that split away from it on the
/// bass, like a tape losing its registration.
private struct NeonCover: View {
    @ObservedObject var player: MusicPlayer
    let path: String?
    let magenta: Color
    let cyan: Color
    let yellow: Color

    var body: some View {
        ZStack {
            SynthSun(yellow: yellow, magenta: magenta)
                .frame(width: 190, height: 190)
                .offset(y: -18)
            NeonSplit(spectrum: player.spectrum, playing: player.isPlaying, magenta: magenta, cyan: cyan) {
                cover
            }
            .id(path ?? "none")
            .transition(.asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            ))
        }
        .frame(width: 236, height: 236)
        .padding(.vertical, -20)
        .animation(.kBouncy, value: path)
    }

    private var cover: some View {
        ZStack {
            Rectangle().fill(Color.black.opacity(0.6))
            if let image = ArtworkCache.shared.image(path) {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: 40, weight: .heavy))
                    .foregroundStyle(LinearGradient(colors: [yellow, magenta], startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(width: 140, height: 140)
        .clipped()
        .overlay(Rectangle().stroke(magenta, lineWidth: 1.5))
        .shadow(color: magenta.opacity(0.8), radius: 12)
    }
}

/// Splits its content into cyan and magenta copies by the bass level.
private struct NeonSplit<Content: View>: View {
    @ObservedObject var spectrum: AudioSpectrum
    let playing: Bool
    let magenta: Color
    let cyan: Color
    @ViewBuilder let content: Content

    private var bass: CGFloat {
        let bands = spectrum.bands
        guard playing, !bands.isEmpty else { return 0 }
        let low = bands.prefix(max(2, bands.count / 10))
        return CGFloat(low.reduce(0, +) / Float(low.count))
    }

    var body: some View {
        let split = 1.5 + min(1, bass * 1.2) * 7
        ZStack {
            content.colorMultiply(cyan).opacity(0.7).offset(x: -split, y: split * 0.3).blendMode(.screen)
            content.colorMultiply(magenta).opacity(0.7).offset(x: split, y: -split * 0.3).blendMode(.screen)
            content
        }
        .animation(.spring(response: 0.14, dampingFraction: 0.6), value: split)
    }
}

// MARK: - the newer flagships' play buttons

/// The play button's face for Forge, Frost, Phosphor, Sakura, Tempest,
/// Obsidian and Solitude.
struct NewerFlagshipPlayFace: View {
    let flagship: Flagship
    let playing: Bool
    let hovering: Bool
    let tint: Color

    /// The glyph's colour on each face.
    static func glyph(for flagship: Flagship, playing: Bool, tint: Color) -> Color {
        switch flagship {
        case .forge: return Color(nsColor: Forge.soot)
        case .frost: return .white
        case .phosphor: return playing ? Color(nsColor: Phosphor.tube) : tint
        case .sakura: return Color(nsColor: Sakura.dusk)
        case .obsidian: return Color(nsColor: Obsidian.glass)
        case .solitude: return Color(nsColor: Solitude.night)
        case .dusk: return Color(nsColor: Dusk.ground)
        case .astral: return playing ? Color(nsColor: Astral.white) : tint
        case .calm: return Color(nsColor: Calm.ground)
        default: return Color(nsColor: Tempest.slate)
        }
    }

    var body: some View {
        switch flagship {
        case .forge:
            // a white-hot nut, embers lifting off it while it plays
            ZStack {
                if playing {
                    RisingEmbers(colours: [tint, Color(nsColor: Forge.gold)], count: 5)
                        .frame(width: 70, height: 70)
                }
                NutShape()
                    .fill(RadialGradient(colors: [Color(nsColor: Forge.gold), tint, Color(nsColor: Forge.ember)],
                                         center: .center, startRadius: 2, endRadius: 40))
                    .overlay(NutShape().stroke(Color(nsColor: Forge.gold), lineWidth: 1.2))
                    .shadow(color: tint.opacity(hovering ? 1 : 0.75), radius: hovering ? 18 : 11)
                    .frame(width: 56, height: 56)
            }
        case .frost:
            ZStack {
                if playing {
                    Spinning(period: 8) {
                        SnowflakeShape().stroke(tint.opacity(0.7), lineWidth: 1).frame(width: 72, height: 72)
                    }
                }
                IceCrystal(tint: tint, lit: true)
                    .frame(width: 58, height: 58)
                    .shadow(color: tint.opacity(hovering ? 1 : 0.7), radius: hovering ? 16 : 10)
            }
        case .phosphor:
            ZStack {
                CRTShape(bulge: 3)
                    .fill(playing ? tint : tint.opacity(0.08))
                    .overlay(CRTShape(bulge: 3).stroke(tint, lineWidth: 1.4))
                    .shadow(color: tint.opacity(hovering ? 1 : 0.7), radius: hovering ? 16 : 9)
                if playing { Scanlines(opacity: 0.3).clipShape(CRTShape(bulge: 3)) }
            }
            .frame(width: 62, height: 50)
        case .sakura:
            ZStack {
                Spinning(period: playing ? 10 : 60) {
                    BlossomShape()
                        .fill(RadialGradient(colors: [Color(nsColor: Sakura.lantern), tint], center: .center,
                                             startRadius: 2, endRadius: 34))
                        .frame(width: 64, height: 64)
                }
                .shadow(color: tint.opacity(hovering ? 1 : 0.7), radius: hovering ? 16 : 10)
            }
        case .obsidian:
            // a shard of glass lit cold white, heat glowing beneath it while
            // it plays
            ZStack {
                if playing {
                    RisingEmbers(colours: [Color(nsColor: Obsidian.ember)], count: 3)
                        .frame(width: 64, height: 70)
                }
                ObsidianShard(sheen: tint, lit: true, hot: playing, period: playing ? 3.5 : nil)
                    .shadow(color: tint.opacity(hovering ? 0.9 : 0.55), radius: hovering ? 16 : 9)
                    .frame(width: 56, height: 60)
            }
        case .solitude:
            // a folded slate tile, the ember along its fold while it plays
            ZStack {
                FoldedRect(fold: 12)
                    .fill(tint.opacity(hovering ? 1 : 0.88))
                FoldLine(fold: 12)
                    .stroke(Color(nsColor: Solitude.ember), lineWidth: 2.5)
                    .opacity(playing ? 1 : 0)
            }
            .frame(width: 52, height: 52)
            .animation(Solitude.snap, value: playing)
            .animation(.linear(duration: 0.06), value: hovering)
        case .astral:
            // the guiding star's ring, its astrolabe turning while it plays
            AstralPlayFace(tint: tint, playing: playing, hovering: hovering)
        case .dusk:
            // a ringed planet lit from the sunset side, a ring of stars
            // turning slowly round it while it plays
            ZStack {
                Spinning(period: 36) {
                    ZStack {
                        ForEach(0..<8, id: \.self) { index in
                            DuskStarShape()
                                .fill(index % 2 == 0 ? Color(nsColor: Dusk.moon) : Color(nsColor: Dusk.glow))
                                .frame(width: index % 3 == 0 ? 7 : 4, height: index % 3 == 0 ? 7 : 4)
                                .offset(y: -40)
                                .rotationEffect(.degrees(Double(index) * 45))
                        }
                    }
                    .frame(width: 84, height: 84)
                }
                .opacity(playing ? 1 : 0)
                Ellipse().trim(from: 0.5, to: 1)
                    .stroke(LinearGradient(colors: [tint.opacity(0.4), Color(nsColor: Dusk.glow).opacity(0.8)],
                                           startPoint: .leading, endPoint: .trailing), lineWidth: 2)
                    .frame(width: 84, height: 22)
                    .rotationEffect(.degrees(-14))
                Circle()
                    .fill(RadialGradient(colors: [Color(nsColor: Dusk.glow), Color(nsColor: Dusk.rose), tint,
                                                  Color(nsColor: Dusk.plum)],
                                         center: UnitPoint(x: 0.72, y: 0.25), startRadius: 0, endRadius: 50))
                    .overlay(Circle().stroke(Color(nsColor: Dusk.moon).opacity(0.5), lineWidth: 1))
                    .frame(width: 50, height: 50)
                    .shadow(color: Color(nsColor: Dusk.glow).opacity(hovering ? 0.8 : 0.45), radius: hovering ? 16 : 10)
                Ellipse().trim(from: 0, to: 0.5)
                    .stroke(LinearGradient(colors: [tint.opacity(0.8), Color(nsColor: Dusk.moon)],
                                           startPoint: .leading, endPoint: .trailing), lineWidth: 2)
                    .frame(width: 84, height: 22)
                    .rotationEffect(.degrees(-14))
            }
            .scaleEffect(hovering ? 1.05 : 1)
            .animation(Dusk.rise, value: playing)
            .animation(Dusk.snap, value: hovering)
        case .calm:
            // a soft tile of both colours, a ring breathing round it while
            // it plays
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color(nsColor: Calm.glow).opacity(playing ? 0.5 : 0), lineWidth: 1.5)
                    .frame(width: 64, height: 64)
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(LinearGradient(colors: [tint, Color(nsColor: Calm.glow)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 54, height: 54)
                    .scaleEffect(hovering ? 1.04 : 1)
            }
            .animation(Calm.snap, value: playing)
            .animation(Calm.snap, value: hovering)
        default:
            ZStack {
                if playing {
                    CrackleRing(colour: tint).frame(width: 74, height: 74)
                }
                DiamondShape()
                    .fill(LinearGradient(colors: [Color(nsColor: Tempest.flash), tint], startPoint: .top, endPoint: .bottom))
                    .shadow(color: tint.opacity(hovering ? 1 : 0.75), radius: hovering ? 18 : 11)
                    .frame(width: 60, height: 60)
            }
        }
    }
}

// MARK: - the newer flagships' covers

/// The cover for Forge, Frost, Phosphor, Sakura, Tempest, Obsidian and Solitude: each frames the
/// artwork its own way and moves with the music.
private struct NewerFlagshipCover: View {
    let flagship: Flagship
    @ObservedObject var player: MusicPlayer
    let path: String?
    let accent: Color
    let highlight: Color

    var body: some View {
        ZStack {
            RadialSpectrum(spectrum: player.spectrum, tint: accent, playing: player.isPlaying, inner: 90)
                .frame(width: 236, height: 236)
                .opacity(flagship == .phosphor ? 0.55 : 0.75)
            surroundings
            disc
                .id(path ?? "none")
                .transition(arrival)
        }
        .frame(width: 236, height: 236)
        .padding(.vertical, -20)
        .animation(.spring(response: 0.6, dampingFraction: 0.75), value: path)
    }

    /// What goes on round the cover.
    @ViewBuilder private var surroundings: some View {
        switch flagship {
        case .forge:
            Circle()
                .fill(RadialGradient(colors: [accent.opacity(player.isPlaying ? 0.45 : 0.2), .clear],
                                     center: .center, startRadius: 40, endRadius: 118))
            RisingEmbers(colours: [accent, highlight, Color(nsColor: Forge.ember)], count: 9)
                .opacity(player.isPlaying ? 1 : 0.3)
        case .frost:
            Spinning(period: player.isPlaying ? 20 : 90) {
                SnowflakeShape()
                    .stroke(LinearGradient(colors: [.white.opacity(0.5), accent.opacity(0.3)], startPoint: .top, endPoint: .bottom),
                            lineWidth: 1.2)
                    .frame(width: 214, height: 214)
            }
            FallingSnow(colour: .white.opacity(0.85), count: 9)
                .opacity(player.isPlaying ? 1 : 0.35)
        case .phosphor:
            HexScroll(colour: accent.opacity(0.3))
                .frame(width: 200, height: 200)
                .clipped()
                .opacity(player.isPlaying ? 1 : 0.4)
        case .sakura:
            ForEach(0..<6, id: \.self) { index in
                Blossom(colour: accent, heart: highlight, open: player.isPlaying)
                    .frame(width: 18, height: 18)
                    .offset(y: -96)
                    .rotationEffect(.degrees(Double(index) * 60 + 15))
                    .animation(.spring(response: 0.6, dampingFraction: 0.6).delay(Double(index) * 0.06), value: player.isPlaying)
            }
            DriftingPetals(colours: [accent, accent.opacity(0.6), .white], count: 9)
                .opacity(player.isPlaying ? 1 : 0.35)
        case .obsidian:
            Circle()
                .fill(RadialGradient(colors: [Color(nsColor: Obsidian.ember).opacity(player.isPlaying ? 0.22 : 0.08), .clear],
                                     center: .center, startRadius: 50, endRadius: 118))
            Spinning(period: player.isPlaying ? 40 : 160) {
                Circle()
                    .stroke(LinearGradient(colors: [highlight.opacity(0.45), accent.opacity(0.08), highlight.opacity(0.3)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: 0.8, dash: [38, 6, 14, 5, 60, 4]))
                    .frame(width: 200, height: 200)
            }
            RisingEmbers(colours: [Color(nsColor: Obsidian.ember)], count: 4)
                .frame(width: 150, height: 200)
                .opacity(player.isPlaying ? 0.9 : 0.25)
        case .solitude:
            // a square of slate hairline round the cover, the ember on its
            // corner while it plays
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .stroke(accent.opacity(0.22), lineWidth: 1)
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 24))
                    path.addLine(to: .zero)
                    path.addLine(to: CGPoint(x: 24, y: 0))
                }
                .stroke(Color(nsColor: Solitude.ember), lineWidth: 1.5)
                .opacity(player.isPlaying ? 1 : 0.3)
            }
            .frame(width: 176, height: 176)
            .animation(Solitude.snap, value: player.isPlaying)
        case .astral:
            // the astrolabe round the cover, turning with the music
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [accent.opacity(player.isPlaying ? 0.32 : 0.12),
                                                  Color(nsColor: Astral.violet).opacity(player.isPlaying ? 0.16 : 0.05), .clear],
                                         center: .center, startRadius: 50, endRadius: 122))
                Astrolabe(ink: accent, spark: highlight, period: 48, orbits: true)
                    .frame(width: 206, height: 206)
                    .opacity(player.isPlaying ? 0.9 : 0.4)
            }
            .animation(.easeOut(duration: 0.4), value: player.isPlaying)
        case .dusk:
            // the evening behind the cover, a few stars out round it
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [accent.opacity(player.isPlaying ? 0.3 : 0.12),
                                                  Color(nsColor: Dusk.rose).opacity(player.isPlaying ? 0.14 : 0.05),
                                                  highlight.opacity(player.isPlaying ? 0.1 : 0.03), .clear],
                                         center: .center, startRadius: 50, endRadius: 122))
                DuskTwinkle(size: 8, period: 2.8, live: player.isPlaying).offset(x: 86, y: -70)
                DuskTwinkle(colour: highlight, size: 5, period: 3.6, live: player.isPlaying).offset(x: -90, y: -52)
                DuskTwinkle(colour: accent, size: 5, period: 2.2, live: player.isPlaying).offset(x: 78, y: 64)
            }
            .animation(.easeOut(duration: 0.3), value: player.isPlaying)
        case .calm:
            // a soft halo of both colours behind the cover
            Circle()
                .fill(RadialGradient(colors: [accent.opacity(player.isPlaying ? 0.3 : 0.12),
                                              highlight.opacity(player.isPlaying ? 0.14 : 0.05), .clear],
                                     center: .center, startRadius: 50, endRadius: 118))
                .animation(.easeOut(duration: 0.3), value: player.isPlaying)
        default:
            if player.isPlaying {
                CrackleRing(colour: accent).frame(width: 178, height: 178)
            }
            RainStreaks(colour: accent.opacity(0.5), count: 14)
                .opacity(player.isPlaying ? 1 : 0.3)
        }
    }

    private var arrival: AnyTransition {
        switch flagship {
        case .forge: return .asymmetric(insertion: .scale(scale: 1.25).combined(with: .opacity),
                                        removal: .offset(y: 30).combined(with: .opacity))
        case .frost: return .asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity),
                                        removal: .scale(scale: 1.1).combined(with: .opacity))
        case .phosphor: return .asymmetric(insertion: .opacity.combined(with: .offset(y: -12)),
                                           removal: .scale(scale: 0.02).combined(with: .opacity))
        case .sakura: return .asymmetric(insertion: .scale(scale: 0.4).combined(with: .opacity),
                                         removal: .offset(x: 60, y: 20).combined(with: .opacity))
        case .obsidian: return .asymmetric(insertion: .scale(scale: 0.97).combined(with: .opacity),
                                           removal: .scale(scale: 1.03).combined(with: .opacity))
        case .solitude: return .asymmetric(insertion: .offset(x: 14).combined(with: .opacity),
                                           removal: .offset(x: -14).combined(with: .opacity))
        case .astral: return .asymmetric(insertion: .scale(scale: 0.2).combined(with: .opacity),
                                         removal: .scale(scale: 1.12).combined(with: .opacity))
        case .dusk: return .asymmetric(insertion: .offset(y: 16).combined(with: .opacity),
                                       removal: .offset(y: 16).combined(with: .opacity))
        case .calm: return .asymmetric(insertion: .scale(scale: 0.94).combined(with: .opacity),
                                       removal: .opacity)
        default: return .asymmetric(insertion: .scale(scale: 1.15).combined(with: .opacity), removal: .opacity)
        }
    }

    private var disc: some View {
        let shape = coverShape
        return ZStack {
            shape.fill(RadialGradient(colors: [accent.opacity(0.35), Color.black.opacity(0.8)],
                                      center: .center, startRadius: 4, endRadius: 80))
            if let image = ArtworkCache.shared.image(path) {
                if flagship == .phosphor {
                    // a green-screen picture: monochrome, tinted by the phosphor
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .grayscale(1)
                        .colorMultiply(accent)
                        .contrast(1.3)
                } else {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                }
            } else {
                Image(systemName: placeholder)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(LinearGradient(colors: [.white, accent], startPoint: .top, endPoint: .bottom))
            }
            if flagship == .phosphor { Scanlines(opacity: 0.3) }
            if flagship == .obsidian { GlintSweep(colour: .white, strength: 0.25, period: 9, duration: 1.4, delay: 0.6) }
        }
        .frame(width: 150, height: 150)
        .clipShape(shape)
        .overlay(shape.stroke(LinearGradient(colors: flagship == .solitude ? [accent.opacity(0.5), accent.opacity(0.2)]
                                                                           : [highlight, accent],
                                             startPoint: .topLeading, endPoint: .bottomTrailing),
                              lineWidth: flagship == .solitude ? 1 : 1.4))
        // Solitude doesn't glow
        .shadow(color: accent.opacity(flagship == .solitude ? 0 : flagship == .calm || flagship == .dusk || flagship == .astral ? 0.35 : 0.8), radius: 16)
        .shadow(color: highlight.opacity(flagship == .solitude ? 0 : flagship == .calm ? 0.2 : flagship == .dusk || flagship == .astral ? 0.28 : 0.35), radius: 30)
    }

    private var coverShape: AnyShape {
        switch flagship {
        case .forge: return AnyShape(NutShape())
        case .frost: return AnyShape(HexagonShape())
        case .phosphor: return AnyShape(CRTShape(bulge: 4))
        case .sakura: return AnyShape(Circle())
        case .obsidian: return AnyShape(ChippedRect(chip: 22, radius: 4))
        case .solitude: return AnyShape(FoldedRect(fold: 20))
        case .dusk, .astral: return AnyShape(Circle())
        case .calm: return AnyShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        default: return AnyShape(DiamondShape())
        }
    }

    private var placeholder: String {
        switch flagship {
        case .forge: return "flame"
        case .frost: return "snowflake"
        case .phosphor: return "terminal"
        case .sakura: return "leaf"
        case .obsidian: return "diamond"
        case .solitude: return "moon"
        case .dusk: return "moon.stars"
        case .astral: return "sparkles"
        case .calm: return "music.note"
        default: return "cloud.bolt"
        }
    }
}
