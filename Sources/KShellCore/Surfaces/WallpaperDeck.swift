import AppKit
import AVFoundation
import CryptoKit
import SwiftUI

// MARK: - the launcher

/// The wallpaper deck: every wallpaper as a card in a fanned hand along the
/// bottom of the screen, the chosen one big in the middle, the rest falling
/// away round a gentle curve. Left and right slide the hand along; return
/// puts the middle card on the desktop; space shows it across the whole
/// screen first; `c` puts it on and dresses everything in its colours
/// (Chameleon). Tab turns to wallhaven.cc for new ones.
public final class WallpaperLauncher {
    private let viewModel: BarViewModel
    private let directories: [URL]
    private let downloads: URL
    private let themes: () -> ThemeLauncherConfig
    private let reload: () -> Void
    private var panel: DeckPanel?
    private var model: DeckModel?

    public init(viewModel: BarViewModel, directories: [URL], downloads: URL, margin: CGFloat = 0,
                themes: @escaping () -> ThemeLauncherConfig = { ThemeLauncherConfig() },
                reload: @escaping () -> Void = {}) {
        self.viewModel = viewModel
        self.directories = directories
        self.downloads = downloads
        self.themes = themes
        self.reload = reload
        // Make every card's small picture once, in the background, so the deck
        // never waits on decoding a 6 MB PNG while it deals.
        let folders = directories + [downloads]
        DispatchQueue.global(qos: .background).async {
            for card in DeckModel.listing(folders, themes: themes()) { _ = DeckThumbs.thumbnail(for: card) }
        }
    }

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

            let model = DeckModel(directories: directories, downloads: downloads, themes: themes,
                                  wearing: viewModel.theme.name, accent: viewModel.theme.accent.map {
                                      String(format: "#%02x%02x%02x", Int($0.r * 255), Int($0.g * 255), Int($0.b * 255))
                                  })
            model.onClose = { [weak self] in self?.hide() }
            model.onApplied = { [weak self] in self?.reload() }
            let panel = DeckPanel(screen: screen, content: DeckView(model: model, viewModel: viewModel))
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

// MARK: - the window

/// A clear window over the whole screen: the deck along the bottom, the
/// preview filling it. It takes the keyboard the way the menus do — key
/// window of a background app, never activating it.
final class DeckPanel: NSPanel {
    var onScroll: ((Int) -> Void)?
    private var carry: CGFloat = 0

    init<Content: View>(screen: NSScreen, content: Content) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = WindowLevel.overlay
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        let host = NSHostingView(rootView: content)
        host.frame = NSRect(origin: .zero, size: screen.frame.size)
        host.autoresizingMask = [.width, .height]
        contentView = host
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func present(attempt: Int = 0) {
        makeKeyAndOrderFront(nil)
        makeKey()
        guard !isKeyWindow, attempt < 6 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.present(attempt: attempt + 1) }
    }

    /// The wheel and the trackpad slide the hand: a notch or a short swipe a card.
    override func sendEvent(_ event: NSEvent) {
        guard event.type == .scrollWheel else { return super.sendEvent(event) }
        if event.phase == .began { carry = 0 }
        let sideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        let delta = sideways ? -event.scrollingDeltaX : -event.scrollingDeltaY
        carry += event.hasPreciseScrollingDeltas ? delta / 55 : delta
        while carry >= 1 { carry -= 1; onScroll?(1) }
        while carry <= -1 { carry += 1; onScroll?(-1) }
    }

    /// A key nothing took: no beep.
    override func noResponder(for eventSelector: Selector) {
        if eventSelector == #selector(NSResponder.keyDown(with:)) { return }
        super.noResponder(for: eventSelector)
    }
}

// MARK: - the cards and what they do

final class DeckModel: ObservableObject {
    enum Source { case mine, wallhaven }

    struct Card: Identifiable, Equatable {
        enum Kind: Equatable {
            case still(URL)
            case video(URL)
            /// one of lwp's shaders, and a still of it
            case shader(String, URL)
            case wallhaven(WallhavenItem)
        }
        let id: String
        let name: String
        let kind: Kind
        let detail: String

        var live: Bool {
            switch kind {
            case .video, .shader: true
            default: false
            }
        }

        /// A picture file of it, where there is one on disk.
        var picture: URL? {
            switch kind {
            case .still(let url), .shader(_, let url): url
            default: nil
            }
        }
    }

    @Published var source: Source = .mine
    @Published var mine: [Card] = []
    @Published var hub: [Card] = []
    @Published var index = 0
    @Published var position: Double = 0
    @Published var dealt = false
    @Published var previewing = false
    @Published var query = ""
    @Published var searching = false
    @Published var sort: WallhavenSort = .toplist
    @Published var inYourColours = false
    @Published var anime = false
    @Published var loading = false
    @Published var note: String?
    @Published var busy: String?
    @Published var thumbs: [String: NSImage] = [:]
    @Published var sharp: [String: NSImage] = [:]
    @Published var palettes: [String: [String]] = [:]
    @Published var current: String?

    let directories: [URL]
    let downloads: URL
    let themes: () -> ThemeLauncherConfig
    let wearing: String?
    let accent: String?
    var onClose: () -> Void = {}
    var onApplied: () -> Void = {}

    private var page = 1
    private var lastPage = 1
    private var seed: String?
    private var mineIndex = 0
    private var hubQuery = ""
    private var pending = Set<String>()
    private var sharpening: String?
    private var noteClear: DispatchWorkItem?

    init(directories: [URL], downloads: URL, themes: @escaping () -> ThemeLauncherConfig, wearing: String?, accent: String?) {
        self.directories = directories
        self.downloads = downloads
        self.themes = themes
        self.wearing = wearing
        self.accent = accent
        mine = DeckModel.listing(directories + [downloads], themes: themes())
        current = DeckModel.onDesktop(in: mine)
        index = mine.firstIndex { $0.id == current } ?? 0
        position = Double(index)
    }

    var cards: [Card] {
        guard source == .mine, !query.isEmpty else { return source == .mine ? mine : hub }
        return mine.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var selected: Card? { cards.indices.contains(index) ? cards[index] : nil }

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
        let count = cards.count
        guard count > 0 else { return }
        let clamped = max(0, min(count - 1, target))
        // Both in one animated change: set apart, SwiftUI drew them in one
        // update without the animation, and the hand jumped instead of sliding.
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
        if source == .wallhaven, clamped >= hub.count - 6 { more() }
    }

    func step(_ delta: Int) { select(index + delta) }

    func random() {
        guard cards.count > 1 else { return }
        var pick = index
        while pick == index { pick = Int.random(in: 0..<cards.count) }
        select(pick)
    }

    /// Drag: the hand follows the pointer, then settles on a card.
    func drag(to value: Double) { position = max(-0.4, min(Double(cards.count) - 0.6, value)) }

    func togglePreview() {
        guard selected != nil else { return }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { previewing.toggle() }
        prefetch()
    }

    // MARK: switching to wallhaven and back

    func switchSource() {
        withAnimation(.easeIn(duration: 0.2)) { dealt = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [self] in
            if source == .mine {
                mineIndex = index
                source = .wallhaven
                query = hubQuery
                index = 0
                if hub.isEmpty { search() }
            } else {
                hubQuery = query
                source = .mine
                query = ""
                index = min(mineIndex, max(0, mine.count - 1))
            }
            position = Double(index)
            prefetch()
            dealt = true
        }
    }

    func cycleSort() {
        guard source == .wallhaven else { return }
        let all = WallhavenSort.allCases
        sort = all[((all.firstIndex(of: sort) ?? 0) + 1) % all.count]
        search()
    }

    func toggleAnime() {
        guard source == .wallhaven else { return }
        anime.toggle()
        search()
    }

    func toggleYourColours() {
        guard source == .wallhaven else { return }
        inYourColours.toggle()
        search()
    }

    /// Ask wallhaven again from the first page.
    func search() {
        guard source == .wallhaven else { return }
        page = 1
        lastPage = 1
        seed = nil
        hubQuery = query
        loading = true
        let wanted = (query, sort, inYourColours, anime)
        fetch(page: 1) { [self] result in
            guard (query, sort, inYourColours, anime) == wanted else { return }
            switch result {
            case .success(let found):
                withAnimation(.easeIn(duration: 0.15)) { dealt = false }
                hub = found
                index = 0
                position = 0
                prefetch()
                DispatchQueue.main.async { self.dealt = true }
                if found.isEmpty { say("Nothing on wallhaven for that") }
            case .failure(let error):
                say(error.localizedDescription.isEmpty ? "Couldn't reach wallhaven" : error.localizedDescription)
            }
        }
    }

    private func more() {
        guard !loading, page < lastPage else { return }
        loading = true
        fetch(page: page + 1) { [self] result in
            if case .success(let found) = result {
                let known = Set(hub.map(\.id))
                hub.append(contentsOf: found.filter { !known.contains($0.id) })
            }
        }
    }

    private func fetch(page wanted: Int, done: @escaping (Result<[Card], Error>) -> Void) {
        let colour = inYourColours ? accent.flatMap(Wallhaven.nearest(to:)) : nil
        let (query, sort, seed, anime) = (self.query, self.sort, self.seed, self.anime)
        Task {
            do {
                let found = try await Wallhaven.search(query: query, sort: sort, colour: colour, anime: anime,
                                                       page: wanted, seed: seed)
                await MainActor.run {
                    self.page = wanted
                    self.lastPage = found.last
                    self.seed = found.seed ?? self.seed
                    self.loading = false
                    done(.success(found.items.map(DeckModel.card(for:))))
                }
            } catch {
                await MainActor.run {
                    self.loading = false
                    done(.failure(error))
                }
            }
        }
    }

    // MARK: putting it on

    /// Put the middle card on the desktop; with `colours`, wear its colours too.
    func use(colours: Bool) {
        guard let card = selected, busy == nil else { return }
        switch card.kind {
        case .still(let url):
            Shell.run("lwp stop")
            DeckModel.setDesktop(url)
            finish(card, picture: url, colours: colours)
        case .shader(let name, let url):
            Shell.run("lwp set-builtin \(Shell.quote(name))")
            DeckModel.setDesktop(url)
            finish(card, picture: url, colours: colours)
        case .video(let url):
            Shell.run("lwp set \(Shell.quote(url.path))")
            finish(card, picture: DeckThumbs.frame(of: url), colours: colours)
        case .wallhaven(let item):
            busy = card.id
            say("Fetching \(item.resolution.replacingOccurrences(of: "x", with: "×")) from wallhaven…", sticky: true)
            let folder = downloads
            Task {
                do {
                    let file = try await Wallhaven.save(item, into: folder)
                    await MainActor.run {
                        self.busy = nil
                        Shell.run("lwp stop")
                        DeckModel.setDesktop(file)
                        let saved = Card(id: file.path, name: "wallhaven \(item.id)", kind: .still(file),
                                         detail: "Saved from wallhaven · \(item.resolution.replacingOccurrences(of: "x", with: "×"))")
                        if !self.mine.contains(where: { $0.id == saved.id }) { self.mine.append(saved) }
                        self.finish(saved, picture: file, colours: colours)
                    }
                } catch {
                    await MainActor.run {
                        self.busy = nil
                        self.say("Couldn't download it — \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private func finish(_ card: Card, picture: URL?, colours: Bool) {
        current = card.id
        let config = themes()
        let wearing = self.wearing
        let applied = onApplied
        DispatchQueue.global(qos: .userInitiated).async {
            if let picture {
                if colours {
                    let chameleon = config.themes.first(where: \.fromWallpaper) ?? ThemeDefinition(name: "Chameleon", fromWallpaper: true)
                    _ = ThemeApplier.apply(chameleon, config: config, picture: picture)
                } else {
                    Chameleon.follow(picture, wearing: wearing, config: config)
                }
            }
            DispatchQueue.main.async { applied() }
        }
        onClose()
    }

    static func setDesktop(_ url: URL) {
        for screen in NSScreen.screens {
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
    }

    // MARK: pictures, loaded as the hand moves

    /// Small pictures for the cards in view, a big one for the middle card,
    /// and the colours of each.
    func prefetch() {
        let list = cards
        guard !list.isEmpty else { return }
        let low = max(0, index - 7), high = min(list.count - 1, index + 7)
        for i in low...high {
            let card = list[i]
            guard thumbs[card.id] == nil, !pending.contains(card.id) else { continue }
            pending.insert(card.id)
            Task.detached(priority: abs(i - self.index) <= 2 ? .userInitiated : .utility) {
                let image: NSImage?
                if case .wallhaven(let item) = card.kind {
                    image = await Wallhaven.thumbnail(item)
                } else {
                    image = DeckThumbs.thumbnail(for: card)
                }
                let colours = image.flatMap(DeckThumbs.colours(of:))
                await MainActor.run {
                    self.pending.remove(card.id)
                    if let image { self.thumbs[card.id] = image }
                    if let colours { self.palettes[card.id] = colours }
                }
            }
        }
        sharpen()
    }

    /// The middle card at full size, once the hand has rested on it.
    private func sharpen() {
        guard let card = selected, sharp[card.id] == nil else { return }
        sharpening = card.id
        let delay: Double = card.picture == nil ? 0.35 : 0.12
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard sharpening == card.id, selected?.id == card.id else { return }
            Task.detached(priority: .userInitiated) {
                var image: NSImage?
                switch card.kind {
                case .still(let url), .shader(_, let url):
                    image = Wallhaven.downsampled(url, maxPixel: 2400)
                case .video(let url):
                    image = DeckThumbs.frame(of: url).flatMap { Wallhaven.downsampled($0, maxPixel: 2400) }
                case .wallhaven(let item):
                    if let file = try? await Wallhaven.original(item) { image = Wallhaven.downsampled(file, maxPixel: 2400) }
                }
                let sharpened = image
                await MainActor.run {
                    guard let image = sharpened else { return }
                    // keep a few, not the whole hand
                    if self.sharp.count > 6 { self.sharp = self.sharp.filter { $0.key == self.selected?.id } }
                    self.sharp[card.id] = image
                }
            }
        }
    }

    func say(_ text: String, sticky: Bool = false) {
        noteClear?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { note = text }
        guard !sticky else { return }
        let clear = DispatchWorkItem { [weak self] in withAnimation(.easeIn(duration: 0.3)) { self?.note = nil } }
        noteClear = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: clear)
    }

    // MARK: what's in the folders

    static let imageTypes: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif", "bmp", "gif"]
    static let videoTypes: Set<String> = ["mp4", "mov", "m4v"]

    /// lwp's shaders, asked once.
    static let shaders: Set<String> = {
        let out = Shell.capture("lwp shaders", timeout: 3)
        return Set(out.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.contains(" ") && !$0.hasSuffix(":") })
    }()

    /// Every wallpaper in the folders, as cards. A still that is the picture
    /// of one of lwp's shaders — a theme pairs them, or it is named after one
    /// — is that shader's card.
    static func listing(_ folders: [URL], themes: ThemeLauncherConfig) -> [Card] {
        var paired: [String: String?] = [:]
        for theme in themes.themes {
            guard let path = theme.wallpaper else { continue }
            let url = KShellPaths.resolve(path).standardizedFileURL.path
            if let shader = theme.shader, !shader.isEmpty { paired[url] = shader } else if paired[url] == nil { paired[url] = .some(nil) }
        }
        var seen = Set<String>()
        var cards: [Card] = []
        for folder in folders {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { continue }
            for name in names where !name.hasPrefix(".") {
                let url = folder.appendingPathComponent(name).standardizedFileURL
                guard seen.insert(url.path).inserted else { continue }
                let ext = url.pathExtension.lowercased()
                let base = url.deletingPathExtension().lastPathComponent
                let title = pretty(base)
                if videoTypes.contains(ext) {
                    cards.append(Card(id: url.path, name: title, kind: .video(url), detail: "Live · video"))
                } else if imageTypes.contains(ext) {
                    let shader: String? = paired[url.path].map { $0 } ?? (shaders.contains(base) ? base : nil)
                    if let shader {
                        cards.append(Card(id: url.path, name: title, kind: .shader(shader, url), detail: "Live · lwp's \(shader) shader"))
                    } else {
                        let saved = base.hasPrefix("wallhaven-")
                        cards.append(Card(id: url.path, name: saved ? "wallhaven \(base.dropFirst(10))" : title, kind: .still(url),
                                          detail: saved ? "Saved from wallhaven" : "Still · \(folder.lastPathComponent)"))
                    }
                }
            }
        }
        return cards.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func card(for item: WallhavenItem) -> Card {
        let size = item.resolution.replacingOccurrences(of: "x", with: "×")
        let likes = item.favorites >= 1000 ? String(format: "%.1fk", Double(item.favorites) / 1000) : "\(item.favorites)"
        return Card(id: "wallhaven:" + item.id, name: item.category.capitalized + " · " + item.id, kind: .wallhaven(item),
                    detail: "wallhaven · \(size) · ♥ \(likes)")
    }

    /// `eclipse-aurora` → `Eclipse Aurora`.
    static func pretty(_ base: String) -> String {
        base.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
            .split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// The card on the desktop now: lwp's shader while it draws one, else the still.
    static func onDesktop(in cards: [Card]) -> String? {
        if let clock = try? String(contentsOfFile: "/tmp/lwp/clock", encoding: .utf8) {
            let parts = clock.split(separator: " ")
            if parts.count >= 3, let pid = Int32(parts[2]), kill(pid, 0) == 0 {
                let name = String(parts[1])
                if let card = cards.first(where: { if case .shader(name, _) = $0.kind { true } else { false } }) { return card.id }
            }
        }
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        return cards.first { $0.picture?.standardizedFileURL.path == url.standardizedFileURL.path }?.id
    }
}

// MARK: - small pictures, kept on disk

/// Each card's picture at card size, made once and kept as a small JPEG, so
/// opening the deck decodes a few kilobytes a card rather than a whole PNG.
enum DeckThumbs {
    static var folder: URL {
        let url = KShellPaths.cacheDirectory.appendingPathComponent("deck", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func thumbnail(for card: DeckModel.Card) -> NSImage? {
        switch card.kind {
        case .still(let url), .shader(_, let url): return thumbnail(of: url)
        case .video(let url): return frame(of: url).flatMap(thumbnail(of:))
        case .wallhaven: return nil
        }
    }

    /// Any picture file at card size, kept on disk.
    static func thumbnail(of source: URL) -> NSImage? {
        let stamp = (try? FileManager.default.attributesOfItem(atPath: source.path)[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? 0
        let key = SHA256.hash(data: Data("\(source.path)|\(stamp)".utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent(key + ".jpg")
        if let image = NSImage(contentsOf: file) { return image }
        guard let image = Wallhaven.downsampled(source, maxPixel: 760),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        if let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.84]) { try? data.write(to: file) }
        return image
    }

    /// A still from a video, kept beside the thumbnails.
    static func frame(of video: URL) -> URL? {
        let key = SHA256.hash(data: Data(video.path.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent("frame-" + key + ".png")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 2400, height: 2400)
        guard let cg = try? generator.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: nil),
              let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]),
              (try? data.write(to: file)) != nil else { return nil }
        return file
    }

    /// The five colours Chameleon would dress everything in.
    static func colours(of image: NSImage) -> [String]? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let palette = WallpaperColours.palette(for: cg) else { return nil }
        return [palette.accent, palette.highlight, palette.mid, palette.text, palette.bg]
    }
}

// MARK: - the view

/// Where everything sits, from the screen's size.
struct DeckMetrics {
    let size: CGSize
    /// How tall a card is for its width.
    var aspect: CGFloat = 0.625
    var cardWidth: CGFloat { min(max(size.width * 0.25, 300), 620) }
    var cardHeight: CGFloat { cardWidth * aspect }
    var spacing: CGFloat { cardWidth * 0.5 }
    var radius: CGFloat { size.width * 1.1 }
    /// Radians between neighbours round the curve.
    var step: Double { Double(spacing / radius) }
    var centre: CGPoint { CGPoint(x: size.width / 2, y: size.height - 156 - cardHeight / 2) }
}

/// A card's place round the curve: across, down as it falls away from the
/// middle, tilted with the curve, smaller and darker. Animating the one number
/// keeps every card on the curve as the hand slides, rather than cutting
/// across it.
struct ArcPlacement: ViewModifier, Animatable {
    var offset: Double
    let metrics: DeckMetrics

    var animatableData: Double {
        get { offset }
        set { offset = newValue }
    }

    func body(content: Content) -> some View {
        let angle = offset * metrics.step
        let a = abs(offset)
        let x = metrics.radius * CGFloat(sin(angle))
        let y = metrics.radius * CGFloat(1 - cos(angle))
        let scale = max(0.56, 1 - 0.14 * min(a, 1) - 0.075 * max(a - 1, 0))
        let lift = 16 * CGFloat(max(0, 1 - a))
        let fade = a <= 4 ? 1 : max(0, 1 - (a - 4) / 1.5)
        return content
            .scaleEffect(scale)
            .brightness(-0.09 * min(a, 3))
            .saturation(1 - 0.12 * min(a, 3))
            .rotationEffect(.radians(angle * 0.9))
            .offset(x: x, y: y - lift)
            .opacity(fade)
    }
}

/// Dealt from below as the deck opens, dropped away as it closes.
struct Dealt: ViewModifier {
    let dealt: Bool
    let offset: Double
    let height: CGFloat

    func body(content: Content) -> some View {
        content
            .offset(y: dealt ? 0 : height * 0.5 + 40 * CGFloat(abs(offset)))
            .rotationEffect(.degrees(dealt ? 0 : offset * 5))
            .opacity(dealt ? 1 : 0)
    }
}

struct DeckView: View {
    @ObservedObject var model: DeckModel
    @ObservedObject var viewModel: BarViewModel
    @FocusState private var focused: Bool
    @FocusState private var fieldFocused: Bool
    @State private var dragFrom: Double?

    private var accent: Color { viewModel.theme.accent?.color ?? .white }
    private var font: String { viewModel.appearance.fontFamily }

    var body: some View {
        GeometryReader { geo in
            let m = DeckMetrics(size: geo.size)
            ZStack {
                scrim(m)
                if model.previewing, let card = model.selected { preview(card, m) }
                glow(m)
                deck(m)
                    .offset(y: model.previewing ? m.cardHeight * 1.4 : 0)
                    .opacity(model.previewing ? 0 : 1)
                header(m)
                    .opacity(model.previewing ? 0 : 1)
                info(m)
                    .opacity(model.previewing ? 0 : 1)
                hints(m)
                if let note = model.note { noteView(note, m) }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.leftArrow, phases: .held) { _ in key { model.step(-1) } }
        .onKeyPress(.rightArrow, phases: .held) { _ in key { model.step(1) } }
        .onKeyPress("h", phases: .held) { _ in letter { model.step(-1) } }
        .onKeyPress("l", phases: .held) { _ in letter { model.step(1) } }
        .onKeyPress("H", phases: .held) { _ in letter { model.step(-5) } }
        .onKeyPress("L", phases: .held) { _ in letter { model.step(5) } }
        .onKeyPressOnce("g", passThrough: fieldFocused) { model.select(0); return .handled }
        .onKeyPressOnce("G", passThrough: fieldFocused) { model.select(model.cards.count - 1); return .handled }
        .onKeyPressOnce("r", passThrough: fieldFocused) { model.random(); return .handled }
        .onKeyPressOnce("c", passThrough: fieldFocused) { model.use(colours: true); return .handled }
        .onKeyPressOnce("p", passThrough: fieldFocused) { model.togglePreview(); return .handled }
        .onKeyPressOnce(.space, passThrough: fieldFocused) { model.togglePreview(); return .handled }
        .onKeyPressOnce("s", passThrough: fieldFocused) { model.cycleSort(); return .handled }
        .onKeyPressOnce("m", passThrough: fieldFocused) { model.toggleYourColours(); return .handled }
        .onKeyPressOnce("a", passThrough: fieldFocused) { model.toggleAnime(); return .handled }
        .onKeyPressOnce("/", passThrough: fieldFocused) { startSearch(); return .handled }
        .onKeyPressOnce(.tab, passThrough: fieldFocused) { model.switchSource(); return .handled }
        .onKeyPressOnce(.return, passThrough: fieldFocused) { model.use(colours: false); return .handled }
        .onKeyPress(.escape) { escape(); return .handled }
        .onExitCommand { escape() }
        .onAppear { refocus() }
        .onPanelKey { if !fieldFocused { refocus() } }
    }

    // MARK: layers

    /// The screen dimmed a little, the bottom more, so the cards stand out
    /// against any wallpaper. A click on it closes the deck (or the preview).
    private func scrim(_ m: DeckMetrics) -> some View {
        ZStack {
            Color.black.opacity(0.16)
            LinearGradient(stops: [
                .init(color: .clear, location: 0.3),
                .init(color: .black.opacity(0.42), location: 0.62),
                .init(color: .black.opacity(0.78), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .opacity(model.dealt && !model.previewing ? 1 : 0)
        .animation(.easeInOut(duration: 0.3), value: model.dealt)
        .animation(.easeInOut(duration: 0.3), value: model.previewing)
        .contentShape(Rectangle())
        .onTapGesture { escape() }
    }

    /// The middle card's colours, blurred into a glow behind the hand.
    private func glow(_ m: DeckMetrics) -> some View {
        ZStack {
            if let card = model.selected, let image = model.thumbs[card.id] {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: m.cardWidth * 2.6, height: m.cardHeight * 1.9)
                    .blur(radius: 70)
                    .opacity(0.55)
                    .id(card.id)
                    .transition(.opacity)
            }
        }
        .position(x: m.centre.x, y: m.centre.y + m.cardHeight * 0.2)
        .opacity(model.dealt && !model.previewing ? 1 : 0)
        .animation(.easeInOut(duration: 0.45), value: model.selected?.id)
        .animation(.easeInOut(duration: 0.3), value: model.dealt)
        .allowsHitTesting(false)
    }

    private func deck(_ m: DeckMetrics) -> some View {
        let list = model.cards
        let low = max(0, Int((model.position - 6.5).rounded(.down)))
        let high = min(list.count - 1, Int((model.position + 6.5).rounded(.up)))
        return ZStack {
            if list.isEmpty {
                emptyHand(m)
            } else if low <= high {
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

    private func placedCard(_ card: DeckModel.Card, at i: Int, _ m: DeckMetrics) -> some View {
        let offset = Double(i) - model.position
        let away = min(Double(abs(i - model.index)), 8)
        let image: NSImage? = model.sharp[card.id] ?? model.thumbs[card.id]
        let deal = Animation.spring(response: 0.62, dampingFraction: 0.8).delay(model.dealt ? 0.03 * away : 0.015 * away)
        let view = DeckCardView(card: card, image: image, selected: i == model.index, current: card.id == model.current,
                                busy: model.busy == card.id, accent: accent, font: font,
                                width: m.cardWidth, height: m.cardHeight)
        return view
            .modifier(ArcPlacement(offset: offset, metrics: m))
            .modifier(Dealt(dealt: model.dealt, offset: Double(i - model.index), height: m.size.height))
            .animation(deal, value: model.dealt)
            .zIndex(-abs(offset))
            .onTapGesture {
                if i == model.index { model.use(colours: false) } else { model.select(i) }
            }
            .id(card.id)
    }

    private func emptyHand(_ m: DeckMetrics) -> some View {
        VStack(spacing: 10) {
            if model.loading {
                ProgressView().controlSize(.regular).tint(.white)
                Text("Finding wallpapers on wallhaven…")
            } else {
                Image(systemName: "rectangle.stack").font(.system(size: 30, weight: .light))
                Text(model.source == .mine ? "No wallpapers here" : "Nothing found")
            }
        }
        .font(.custom(font, size: 14))
        .foregroundColor(.white.opacity(0.8))
        .opacity(model.dealt ? 1 : 0)
    }

    /// Yours or wallhaven; wallhaven's order and search.
    private func header(_ m: DeckMetrics) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                sourcePill("Yours", count: model.mine.count, on: model.source == .mine)
                sourcePill("Wallhaven", count: nil, on: model.source == .wallhaven)
            }
            .padding(4)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))

            HStack(spacing: 8) {
                if model.source == .wallhaven {
                    HStack(spacing: 3) {
                        ForEach(WallhavenSort.allCases, id: \.self) { sort in
                            chip(sort.label, on: model.sort == sort) {
                                model.sort = sort
                                model.search()
                            }
                        }
                        chip("◐ In your colours", on: model.inYourColours) { model.toggleYourColours() }
                        chip("Anime", on: model.anime) { model.toggleAnime() }
                    }
                    .padding(3)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                if model.searching || !model.query.isEmpty { searchField }
                if model.loading, !model.cards.isEmpty { ProgressView().controlSize(.small).tint(.white) }
            }
            .frame(height: 30)
        }
        .position(x: m.centre.x, y: m.centre.y - m.cardHeight / 2 - 74)
        .opacity(model.dealt ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: model.dealt)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: model.source)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: model.searching)
    }

    private func sourcePill(_ title: String, count: Int?, on: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title)
            if let count { Text("\(count)").opacity(0.6) }
        }
        .font(.custom(font, size: 12.5).weight(on ? .semibold : .regular))
        .foregroundColor(on ? .black.opacity(0.85) : .white.opacity(0.8))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background { if on { Capsule().fill(accent).shadow(color: accent.opacity(0.6), radius: 10) } }
        .contentShape(Capsule())
        .onTapGesture { if !on { model.switchSource() } }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.custom(font, size: 11))
            .foregroundColor(on ? .black.opacity(0.85) : .white.opacity(0.75))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background { if on { Capsule().fill(accent.opacity(0.9)) } }
            .contentShape(Capsule())
            .onTapGesture(perform: action)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold))
            TextField(model.source == .mine ? "Filter yours" : "Search wallhaven", text: $model.query)
                .textFieldStyle(.plain)
                .font(.custom(font, size: 12))
                .frame(width: 190)
                .focused($fieldFocused)
                .onSubmit {
                    fieldFocused = false
                    model.searching = false
                    model.search()
                    refocus()
                }
                .onChange(of: model.query) { _, _ in
                    if model.source == .mine { model.select(0, animated: false) }
                }
        }
        .foregroundColor(.white.opacity(0.9))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(fieldFocused ? accent.opacity(0.8) : .white.opacity(0.14), lineWidth: 1))
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    /// The middle card's name, what it is, and the colours it would bring.
    private func info(_ m: DeckMetrics) -> some View {
        VStack(spacing: 7) {
            if let card = model.selected {
                Text(card.name)
                    .font(.custom(font, size: 18).weight(.semibold))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.6), radius: 6)
                Text(card.detail)
                    .font(.custom(font, size: 11.5))
                    .foregroundColor(.white.opacity(0.62))
                HStack(spacing: 6) {
                    ForEach(Array((model.palettes[card.id] ?? []).enumerated()), id: \.offset) { _, hex in
                        Circle()
                            .fill(RGBA(hex: hex)?.color ?? .gray)
                            .frame(width: 11, height: 11)
                            .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.6))
                    }
                    if model.palettes[card.id] != nil {
                        Text("its colours  ·  c").font(.custom(font, size: 10.5)).foregroundColor(.white.opacity(0.5))
                    }
                }
                .frame(height: 14)
            }
        }
        .id(model.selected?.id)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.18), value: model.selected?.id)
        .position(x: m.centre.x, y: m.centre.y + m.cardHeight / 2 + 52)
        .opacity(model.dealt ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: model.dealt)
        .allowsHitTesting(false)
    }

    private func hints(_ m: DeckMetrics) -> some View {
        let keys: [(String, String)] = model.previewing
            ? [("←→", "next"), ("⏎", "use it"), ("c", "with its colours"), ("space", "back")]
            : [("←→ h l", "browse"), ("⏎", "use it"), ("space", "preview"), ("c", "with its colours"),
               ("⇥", model.source == .mine ? "wallhaven" : "yours"), ("/", model.source == .mine ? "filter" : "search")]
                + (model.source == .wallhaven ? [("s", "sort"), ("m", "your colours")] : [])
                + [("esc", "close")]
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

    /// The middle card across the whole screen, as the desktop would show it.
    private func preview(_ card: DeckModel.Card, _ m: DeckMetrics) -> some View {
        ZStack(alignment: .bottom) {
            if let image = model.sharp[card.id] ?? model.thumbs[card.id] {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: m.size.width, height: m.size.height)
                    .clipped()
                    .id(card.id)
                    .transition(.opacity)
            } else {
                Color.black
            }
            VStack(spacing: 4) {
                Text(card.name).font(.custom(font, size: 15).weight(.semibold))
                Text(card.detail).font(.custom(font, size: 11)).opacity(0.7)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.bottom, 64)
            .id("caption-" + card.id)
            .transition(.opacity)
        }
        .frame(width: m.size.width, height: m.size.height)
        .animation(.easeInOut(duration: 0.35), value: card.id)
        .transition(.opacity.combined(with: .scale(scale: 1.03)))
        .contentShape(Rectangle())
        .onTapGesture { model.togglePreview() }
    }

    private func noteView(_ text: String, _ m: DeckMetrics) -> some View {
        Text(text)
            .font(.custom(font, size: 11.5))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .position(x: m.centre.x, y: m.centre.y - m.cardHeight / 2 - 128)
            .transition(.opacity.combined(with: .move(edge: .top)))
            .allowsHitTesting(false)
    }

    // MARK: keys

    /// An arrow: always the hand's, even from the search field.
    private func key(_ action: () -> Void) -> KeyPress.Result {
        action()
        return .handled
    }

    /// A letter: the field's while it has the keyboard.
    private func letter(_ action: () -> Void) -> KeyPress.Result {
        if fieldFocused { return .ignored }
        action()
        return .handled
    }

    private func startSearch() {
        model.searching = true
        DispatchQueue.main.async { fieldFocused = true }
    }

    private func escape() {
        if fieldFocused || model.searching {
            fieldFocused = false
            model.searching = false
            if model.source == .mine { model.query = "" }
            refocus()
        } else if model.previewing {
            model.togglePreview()
        } else {
            model.onClose()
        }
    }

    private func refocus() {
        DispatchQueue.main.async { focused = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
    }
}

/// One card: the picture, a sheen, what kind it is.
struct DeckCardView: View {
    let card: DeckModel.Card
    let image: NSImage?
    let selected: Bool
    let current: Bool
    let busy: Bool
    let accent: Color
    let font: String
    let width: CGFloat
    let height: CGFloat

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            shape.fill(Color(white: 0.1))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: width, height: height)
                    .clipped()
                    .transition(.opacity)
            } else {
                ProgressView().controlSize(.small).tint(.white)
                    .frame(width: width, height: height)
            }
            // a sheen across the top, like light on a glossy card
            LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.55, y: 0.45))
                .allowsHitTesting(false)
            HStack(spacing: 5) {
                if card.live { badge("LIVE", symbol: "dot.radiowaves.left.and.right") }
                if current { badge("ON YOUR DESKTOP", symbol: "checkmark") }
            }
            .padding(10)
            if busy {
                ZStack {
                    Color.black.opacity(0.45)
                    ProgressView().controlSize(.regular).tint(.white)
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(selected ? accent : .white.opacity(0.18), lineWidth: selected ? 2 : 1))
        .shadow(color: selected ? accent.opacity(0.42) : .black.opacity(0.55), radius: selected ? 28 : 16, y: selected ? 10 : 12)
        .animation(.easeOut(duration: 0.25), value: image != nil)
        .animation(.easeOut(duration: 0.2), value: selected)
        .contentShape(shape)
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
