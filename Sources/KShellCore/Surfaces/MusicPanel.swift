import AppKit
import SwiftUI

/// The music panel: a bottom sheet with a search tab, a library tab and a
/// player bar — the shell's own music player, replacing an external one.
public final class MusicPanel {
    private let viewModel: BarViewModel
    private let library: MusicLibrary
    private let queue: MusicQueue
    private let playlists: MusicPlaylists
    private let overlay: OverlayLauncher

    public init(
        viewModel: BarViewModel,
        library: MusicLibrary,
        queue: MusicQueue,
        playlists: MusicPlaylists,
        margin: CGFloat = 0
    ) {
        self.viewModel = viewModel
        self.library = library
        self.queue = queue
        self.playlists = playlists
        overlay = OverlayLauncher(
            viewModel: viewModel,
            centered: true,
            size: { screen in
                NSSize(
                    width: min(screen.frame.width * 0.8, 1060),
                    height: min(screen.frame.height * 0.66, 640)
                )
            },
            content: { onClose in
                AnyView(MusicPanelView(
                    viewModel: viewModel,
                    library: library,
                    queue: queue,
                    playlists: playlists,
                    downloads: .shared,
                    player: .shared,
                    onClose: onClose
                ))
            }
        )
        MusicDownloads.shared.onDownloadFinished = { [weak library] in library?.refresh() }
        // The card's spectrum needs the analyser, visualiser or not — set on
        // the overlay, so it's let go however the panel closes (opening
        // another menu closes it too).
        overlay.onShow = { MusicPlayer.shared.spectrumWatched = true }
        overlay.onHide = { MusicPlayer.shared.spectrumWatched = false }
    }

    public func toggle() { visible ? hide() : show() }
    public func show(animated: Bool = true) { overlay.show(animated: animated) }
    public func hide(animated: Bool = true) { overlay.hide(animated: animated) }
    public var visible: Bool { overlay.visible }
}

// MARK: - panel content

struct MusicPanelView: View {
    @ObservedObject var viewModel: BarViewModel
    @ObservedObject var library: MusicLibrary
    @ObservedObject var queue: MusicQueue
    @ObservedObject var playlists: MusicPlaylists
    @ObservedObject var downloads: MusicDownloads
    @ObservedObject var player: MusicPlayer
    let onClose: () -> Void

    enum Tab: String, CaseIterable, Identifiable {
        case search = "Search"
        case library = "Library"
        /// The songs inside the playing track, when it is a full album.
        case album = "Album"
        /// The words of the song playing, when it has any.
        case lyrics = "Lyrics"
        case queue = "Queue"
        case playlists = "Playlists"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .search: return "magnifyingglass"
            case .library: return "music.note.list"
            case .album: return "opticaldisc"
            case .lyrics: return "quote.bubble"
            case .queue: return "list.bullet"
            case .playlists: return "square.stack"
            }
        }
    }

    @State private var tab: Tab = .library
    @State private var query = ""
    /// An armed row per tab, moved with the arrow keys like the theme picker.
    @State private var librarySelection = 0
    @State private var resultSelection = 0
    @State private var queueSelection = 0
    @State private var playlistsSelection = 0
    @State private var albumSelection = 0
    /// The line armed in the lyrics; moving it by hand stops them following
    /// the song for a few seconds.
    @State private var lyricsSelection = 0
    @State private var lyricsBrowsedAt = Date.distantPast
    /// Every track's songs, read from the files as the library is shown.
    @ObservedObject private var songBook = MusicChapters.shared
    /// The words of the song playing, when it has any.
    @ObservedObject private var lyricsStore = MusicLyrics.shared
    /// Which playlist is drilled into, if any, and the armed track inside it.
    @State private var openedPlaylist: String?
    @State private var trackSelection = 0
    /// Naming a playlist: the field takes the keyboard until Enter or Esc.
    @State private var naming = false
    @State private var newName = ""
    @FocusState private var namingFocused: Bool
    @FocusState private var focusedField: Bool
    @FocusState private var panelFocused: Bool
    @Namespace private var pill
    /// The armed row's highlight glides between rows through this.
    @Namespace private var rowGlide

    private var bar: BarConfig { viewModel.appearance }
    private var theme: Theme { viewModel.theme }
    private var accent: Color { theme.accent?.color ?? .accentColor }
    private var highlight: Color { theme.highlight?.color ?? .accentColor }
    private var foreground: Color { theme.foreground?.color ?? .white }
    private var dim: Color { (theme.dim ?? theme.foreground)?.color ?? .gray }
    private var palette: KitPalette { KitPalette(theme: theme, bar: bar) }

    var body: some View {
        panel
        .focusable()
        .focusEffectDisabled()
        .focused($panelFocused)
        .onExitCommand { onClose() }
        .modifier(MusicKeys(
            move: move,
            shiftTab: shiftTab,
            activate: activate,
            togglePlay: { player.toggle() },
            seek: { delta in player.seek(toSeconds: player.position + delta) },
            volume: { delta in player.volume = min(1, max(0, player.volume + delta)) },
            fieldFocused: typing
        ))
        .modifier(VimListKeys(
            move: move,
            jump: jump,
            search: focusSearch,
            fieldFocused: typing
        ))
        .modifier(MusicLetterKeys(
            shiftTab: shiftTab,
            addToQueue: letterA,
            removeFromQueue: letterX,
            savePlaylist: startSavingPlaylist,
            playPlaylist: playArmedPlaylist,
            moveInQueue: shiftArmedInQueue,
            fieldFocused: typing
        ))
        .onAppear {
            library.refresh()
            // Arm the playing track, like the theme picker arming the active theme.
            if let playing = player.current, let at = library.tracks.firstIndex(of: playing) {
                librarySelection = at
            }
            // Claim the keyboard for the panel itself, so the transport keys
            // work before anything is clicked.
            refocusPanel()
        }
        .modifier(MusicFocusKeeper(
            panelFocused: $panelFocused,
            typing: { typing || naming },
            refocus: refocusPanel
        ))
        .onChange(of: library.tracks) { _, tracks in
            librarySelection = min(librarySelection, max(tracks.count - 1, 0))
        }
        .onChange(of: downloads.results) { _, results in
            resultSelection = min(resultSelection, max(results.count - 1, 0))
        }
        .onChange(of: queue.tracks) { _, tracks in
            queueSelection = min(queueSelection, max(tracks.count - 1, 0))
        }
        .onChange(of: tab) { _, new in tabChanged(to: new) }
        .modifier(AlbumFollower(player: player, tab: $tab, selection: $albumSelection))
        .modifier(LyricsFollower(lyrics: lyricsStore, tab: $tab))
    }

    /// The tabs on show: Album only while the playing track has songs inside,
    /// Lyrics only while the song playing has words to show.
    private var visibleTabs: [Tab] {
        Tab.allCases.filter {
            ($0 != .album || !player.chapters.isEmpty) && ($0 != .lyrics || lyricsStore.lyrics != nil)
        }
    }

    /// Search wants the field; Library leaves the keys to the panel.
    private func tabChanged(to new: Tab) {
        if new == .album, let at = player.chapterIndex { albumSelection = at }
        // The new tab's rows cascade in, as they do when the panel opens.
        Motion.reveal()
        if new == .search { focusedField = true } else { refocusPanel() }
    }

    /// Any text field holds the keyboard: the search box, or the playlist name
    /// while it is being typed. Every list and transport binding stands down so
    /// letters and Enter reach the field.
    private var typing: Bool { focusedField || namingFocused }

    /// Focus the panel itself (not the search field), so transport keys land.
    private func refocusPanel() {
        guard !naming else { return }
        focusedField = false
        DispatchQueue.main.async { panelFocused = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { panelFocused = true }
    }

    /// The panel's layout, kept separate from its keyboard so the two type-check
    /// independently.
    private var panel: some View {
        HStack(spacing: 0) {
            // What is playing, big, on the left; the lists on the right.
            NowPlayingCard(player: player, theme: theme, bar: bar)
                .frame(width: 300)
            Rectangle()
                .fill(dim.opacity(0.18))
                .frame(width: 1)
                .padding(.vertical, 14)
            VStack(spacing: 0) {
                header
                if naming { namingRow }
                if !downloads.jobs.filter(\.isActive).isEmpty { downloadsStrip }
                Divider().overlay(dim.opacity(0.18))
                ZStack {
                    content
                        .id(tab)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 18)).combined(with: .scale(scale: 0.97)),
                            removal: .opacity.combined(with: .scale(scale: 1.02))
                        ))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                KitFooter(hints: hints, palette: palette) {
                    Text(status)
                        .font(.custom(bar.fontFamily, size: 10.5))
                        .foregroundColor(foreground.opacity(0.5))
                        .rolls(status)
                }
                .animation(.kLayout, value: tab)
                .animation(.kLayout, value: openedPlaylist)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(PanelSurface(viewModel: viewModel, edge: .top, fallback: SheetShape(radius: 22)))
    }

    /// The index the arrow keys are moving, per tab.
    private var selection: Int {
        switch tab {
        case .search: return resultSelection
        case .library: return librarySelection
        case .album: return albumSelection
        case .lyrics: return lyricsSelection
        case .queue: return queueSelection
        case .playlists: return openedPlaylist == nil ? playlistsSelection : trackSelection
        }
    }

    private var selectionCount: Int {
        switch tab {
        case .search: return downloads.results.count
        case .library: return library.tracks.count
        case .album: return player.chapters.count
        case .lyrics: return lyricsStore.lyrics?.lines.count ?? 0
        case .queue: return queue.tracks.count
        case .playlists:
            if let name = openedPlaylist {
                return playlists.playlist(named: name)?.tracks.count ?? 0
            }
            return playlists.count
        }
    }

    private func setSelection(_ value: Int) {
        switch tab {
        case .search: resultSelection = value
        case .library: librarySelection = value
        case .album: albumSelection = value
        case .lyrics:
            lyricsSelection = value
            lyricsBrowsedAt = Date()
        case .queue: queueSelection = value
        case .playlists:
            if openedPlaylist == nil { playlistsSelection = value } else { trackSelection = value }
        }
    }

    /// `g`/`G`: the ends of whichever list is armed.
    private func jump(_ edge: VimEdge) -> KeyPress.Result {
        let count = selectionCount
        guard count > 0 else { return .handled }
        setSelection(edge == .first ? 0 : count - 1)
        return .handled
    }

    private func move(_ delta: Int) -> KeyPress.Result {
        let count = selectionCount
        guard count > 0 else { return .handled }
        let next = min(max(0, selection + delta), count - 1)
        guard next != selection else { return .handled }
        withAnimation(.kSelect) { setSelection(next) }
        return .handled
    }

    /// Run the armed row: play it in the library, download it in search, play the
    /// playlist in playlists.
    private func activate() -> KeyPress.Result {
        switch tab {
        case .library:
            guard library.tracks.indices.contains(librarySelection) else { return .ignored }
            player.play(library.tracks, startAt: librarySelection)
        case .search:
            guard downloads.results.indices.contains(resultSelection) else { return .ignored }
            downloads.download(downloads.results[resultSelection])
        case .album:
            guard player.chapters.indices.contains(albumSelection) else { return .ignored }
            player.jump(toChapter: albumSelection)
        case .lyrics:
            // sing from the armed line
            guard let lyrics = lyricsStore.lyrics, lyrics.lines.indices.contains(lyricsSelection),
                  let time = lyrics.lines[lyricsSelection].time else { return .ignored }
            player.seek(toSeconds: time + lyrics.offset)
            lyricsBrowsedAt = .distantPast
        case .queue:
            guard queue.tracks.indices.contains(queueSelection) else { return .ignored }
            player.play(queue.tracks, startAt: queueSelection)
        case .playlists:
            if let name = openedPlaylist {
                // Inside a playlist: play from the armed track.
                let tracks = playlists.playlist(named: name)?.tracks ?? []
                guard tracks.indices.contains(trackSelection) else { return .ignored }
                queue.replace(tracks)
                player.play(tracks, startAt: trackSelection)
            } else {
                // On the list: drill in, so tracks can be played or removed.
                guard playlists.playlists.indices.contains(playlistsSelection) else { return .ignored }
                let playlist = playlists.playlists[playlistsSelection]
                guard !playlist.tracks.isEmpty else { return .ignored }
                withAnimation(.kLayout) {
                    openedPlaylist = playlist.name
                    trackSelection = 0
                }
            }
        }
        return .handled
    }

    /// `a` — queue the armed track, or in Playlists add the playing track to the
    /// playlist being looked at.
    private func letterA() -> KeyPress.Result {
        guard tab == .playlists else { return addArmedToQueue() }
        guard let name = openedPlaylist ?? playlists.playlists[safe: playlistsSelection]?.name,
              let playing = player.current
        else { return .ignored }
        playlists.add(playing, to: name)
        return .handled
    }

    /// `x` — dequeue the armed track; in Playlists remove the armed track from
    /// the playlist, or the playlist itself when the list is armed.
    private func letterX() -> KeyPress.Result {
        if let name = openedPlaylist {
            let tracks = playlists.playlist(named: name)?.tracks ?? []
            guard tracks.indices.contains(trackSelection) else { return .ignored }
            playlists.remove(tracks[trackSelection], from: name)
            // Keep the arm on a real row after the list shrinks.
            trackSelection = min(trackSelection, max(tracks.count - 2, 0))
            return .handled
        }
        guard tab == .playlists else { return removeArmedFromQueue() }
        guard playlists.playlists.indices.contains(playlistsSelection) else { return .ignored }
        playlists.remove(named: playlists.playlists[playlistsSelection].name)
        playlistsSelection = min(playlistsSelection, max(playlists.count - 1, 0))
        return .handled
    }

    /// `p` — play the armed playlist without drilling in.
    private func playArmedPlaylist() -> KeyPress.Result {
        guard tab == .playlists, openedPlaylist == nil else { return .ignored }
        guard playlists.playlists.indices.contains(playlistsSelection) else { return .ignored }
        let playlist = playlists.playlists[playlistsSelection]
        guard !playlist.tracks.isEmpty else { return .ignored }
        // A playlist replaces the queue: it is a thing you listen to, not a set
        // of suggestions to merge into whatever was lined up.
        queue.replace(playlist.tracks)
        player.play(playlist.tracks, startAt: 0)
        return .handled
    }

    /// `s` — save the queue as a playlist; the name is typed in the field above.
    private func startSavingPlaylist() -> KeyPress.Result {
        guard !queue.isEmpty else { return .ignored }
        newName = playlists.uniqueName()
        naming = true
        focusedField = false
        DispatchQueue.main.async { namingFocused = true }
        return .handled
    }

    private func commitPlaylistName() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        naming = false
        namingFocused = false
        guard !name.isEmpty, !queue.isEmpty else {
            refocusPanel()
            return
        }
        playlists.save(name: name, tracks: queue.tracks)
        tab = .playlists
        if let at = playlists.playlists.firstIndex(where: { $0.name == name }) {
            playlistsSelection = at
        }
        refocusPanel()
    }

    private func cancelNaming() {
        naming = false
        namingFocused = false
        refocusPanel()
    }

    /// Scroll a list so the armed row stays in view.
    private func keepVisible(_ proxy: ScrollViewProxy, id: String, when value: Int) {
        DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
    }

    /// Run a transport action unless the search field has the keyboard.
    private func transport(_ action: () -> Void) -> KeyPress.Result {
        guard !focusedField else { return .ignored }
        action()
        return .handled
    }

    // MARK: header

    /// The tabs: a segmented track with one lit pill that springs from tab to
    /// tab, its icon hopping as it lands.
    private var header: some View {
        HStack(spacing: 14) {
            HStack(spacing: 2) {
                ForEach(visibleTabs) { item in
                    let on = tab == item
                    Button {
                        withAnimation(.kBouncy) { tab = item }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.icon)
                                .font(.system(size: 11, weight: .semibold))
                                .symbolEffect(.bounce, value: on)
                            Text(item.rawValue)
                                .font(.custom(bar.fontFamily, size: 12))
                        }
                        .foregroundColor(on ? .black.opacity(0.8) : foreground.opacity(0.65))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background {
                            if on {
                                AnyShape(palette.hud ? AnyShape(ChamferShape(cut: 6)) : AnyShape(Capsule()))
                                    .fill(accent)
                                    .shadow(color: accent.opacity(0.5), radius: 8)
                                    .matchedGeometryEffect(id: "tab", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Capsule().fill(Color.white.opacity(0.06)))

            Spacer(minLength: 0)

            if tab == .queue, !queue.isEmpty {
                Button(action: playQueue) {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").font(.system(size: 9))
                        Text("Play queue").font(.custom(bar.fontFamily, size: 11))
                    }
                    .foregroundColor(accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(accent.opacity(0.15)))
                }
                .pressBounce()
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .animation(.kBouncy, value: tab)
    }

    /// The search box's outline: a capsule, or cut corners under the HUD.
    private var fieldShape: AnyShape {
        if palette.hud { return AnyShape(ChamferShape(cut: 8)) }
        if palette.neon { return AnyShape(SlantShape(slant: 12)) }
        return AnyShape(Capsule(style: .continuous))
    }

    /// What the footer says on the left, per tab.
    private var status: String {
        switch tab {
        case .search: return downloads.results.isEmpty ? "YouTube Music" : "\(downloads.results.count) results"
        case .library: return "\(library.tracks.count) tracks"
        case .album: return "\(player.chapters.count) songs"
        case .lyrics:
            guard let lyrics = lyricsStore.lyrics else { return "" }
            let from = lyrics.source == "file" ? "from the file" : "lrclib.net"
            return (lyrics.synced ? "synced · " : "") + from
        case .queue: return "\(queue.count) queued"
        case .playlists:
            if let name = openedPlaylist { return name }
            return "\(playlists.count) playlists"
        }
    }

    /// The keys that matter on this tab.
    private var hints: [(key: String, label: String)] {
        if naming { return [("⏎", "save"), ("esc", "cancel")] }
        switch tab {
        case .search: return [("⏎", "download"), ("/", "search"), ("h l", "tabs")]
        case .library: return [("⏎", "play"), ("a", "queue"), ("space", "pause"), ("h l", "tabs")]
        case .album: return [("⏎", "play this song"), ("space", "pause"), ("h l", "tabs")]
        case .lyrics:
            if lyricsStore.lyrics?.synced == true { return [("⏎", "sing from here"), ("j k", "lines"), ("space", "pause"), ("h l", "tabs")] }
            return [("j k", "scroll"), ("space", "pause"), ("h l", "tabs")]
        case .queue: return [("⏎", "play"), ("x", "remove"), ("J K", "move"), ("s", "save")]
        case .playlists:
            if openedPlaylist != nil { return [("⏎", "play"), ("x", "remove"), ("h", "back")] }
            return [("⏎", "open"), ("p", "play"), ("x", "delete")]
        }
    }

    // MARK: downloads

    private var downloadsStrip: some View {
        VStack(spacing: 6) {
            ForEach(downloads.jobs.filter(\.isActive)) { job in
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundColor(accent)
                    Text(job.title)
                        .font(.custom(bar.fontFamily, size: 11))
                        .foregroundColor(foreground)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(Int(job.progress * 100))%")
                        .font(.custom(bar.fontFamily, size: 11))
                        .foregroundColor(dim)
                        .monospacedDigit()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color.white.opacity(0.05))
                            // The card fills with the accent as it downloads.
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(LinearGradient(
                                    colors: [accent.opacity(0.08), accent.opacity(0.28)],
                                    startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(22, geo.size.width * job.progress))
                                .animation(.kLayout, value: job.progress)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.bottom, 10)
        .animation(.kLayout, value: downloads.jobs)
    }

    // MARK: tabs

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .search: searchTab
        case .library: libraryTab
        case .album: albumTab
        case .lyrics:
            if let lyrics = lyricsStore.lyrics {
                LyricsTabView(lyrics: lyrics, player: player, armed: $lyricsSelection,
                              browsedAt: lyricsBrowsedAt, accent: accent, highlight: highlight,
                              foreground: foreground, dim: dim, font: bar.fontFamily,
                              onSeek: { lyricsBrowsedAt = .distantPast })
            }
        case .queue: queueTab
        case .playlists: playlistsTab
        }
    }

    private var searchTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(accent)
                    .symbolEffect(.bounce, value: query.count)
                TextField("Search YouTube Music, or paste a link…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.custom(bar.fontFamily, size: 13))
                    .foregroundColor(foreground)
                    .focused($focusedField)
                    .onSubmit { downloads.search(query) }
                if downloads.searching {
                    KitSpinner(palette: palette, size: 12)
                } else if !query.isEmpty {
                    Button { downloads.search(query) } label: {
                        Text("Search")
                            .font(.custom(bar.fontFamily, size: 11))
                            .foregroundColor(.black.opacity(0.8))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(accent))
                    }
                    .pressBounce()
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .background(
                fieldShape
                    .fill(Color.white.opacity(focusedField ? 0.09 : 0.05))
                    .overlay(
                        fieldShape
                            .stroke(accent.opacity(focusedField ? 0.6 : 0.15), lineWidth: 1.2)
                    )
                    .shadow(color: accent.opacity(focusedField ? 0.3 : 0), radius: 12)
            )
            .animation(.kHover, value: focusedField)
            .animation(.kBouncy, value: query.isEmpty)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            if downloads.results.isEmpty {
                emptyState(
                    icon: "sparkle.magnifyingglass",
                    title: downloads.searching ? "Searching…" : "Find something to keep",
                    subtitle: "Searches YouTube Music. Results download into your library."
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(downloads.results) { result in
                            SearchRow(
                                result: result,
                                job: downloads.job(for: result),
                                selected: result.id == downloads.results[safe: resultSelection]?.id,
                                accent: accent, dim: dim, foreground: foreground,
                                font: bar.fontFamily,
                                palette: palette,
                                highlight: rowGlide,
                                existing: library.tracks.contains { $0.path.contains("[\(result.id)]") },
                                onDownload: { downloads.download(result) }
                            )
                            .id(result.id)
                            .cascade(downloads.results.firstIndex(of: result) ?? 0)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 14)
                    }
                    .onChange(of: resultSelection) { _, new in
                        guard downloads.results.indices.contains(new) else { return }
                        withAnimation(.kLayout) {
                            proxy.scrollTo(downloads.results[new].id, anchor: .center)
                        }
                    }
                }
            }
        }
        .transition(.asymmetric(
            insertion: .move(edge: .leading).combined(with: .opacity),
            removal: .opacity
        ))
    }

    private var libraryTab: some View {
        Group {
            if library.tracks.isEmpty {
                emptyState(
                    icon: "music.note.list",
                    title: "Library is empty",
                    subtitle: "Downloads land in \(library.directory.path)"
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(library.tracks.enumerated()), id: \.element.id) { index, track in
                            libraryRow(index: index, track: track).id(track.id).cascade(index)
                                .onAppear { songBook.load(track.path) }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    }
                    .onChange(of: librarySelection) { _, new in
                        guard library.tracks.indices.contains(new) else { return }
                        withAnimation(.kLayout) {
                            proxy.scrollTo(library.tracks[new].id, anchor: .center)
                        }
                    }
                }
            }
        }
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .opacity
        ))
    }

    /// The songs inside the playing full album: its cover and name on top,
    /// then every song, the playing one filling as it plays.
    private var albumTab: some View {
        VStack(spacing: 0) {
            if let track = player.current {
                HStack(spacing: 12) {
                    ZStack {
                        if let image = ArtworkCache.shared.image(track.artworkPath) {
                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        } else {
                            Rectangle().fill(Color.white.opacity(0.06))
                            Image(systemName: "opticaldisc").foregroundColor(dim)
                        }
                    }
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .shadow(color: accent.opacity(0.35), radius: 10)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.displayTitle)
                            .font(.custom(bar.fontFamily, size: 14).weight(.semibold))
                            .foregroundColor(foreground)
                            .lineLimit(1)
                        Text("\(track.displayArtist) · \(player.chapters.count) songs · \(MusicTrack.clock(player.duration))")
                            .font(.custom(bar.fontFamily, size: 10.5))
                            .foregroundColor(dim)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 6)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(Array(player.chapters.enumerated()), id: \.offset) { index, song in
                            AlbumSongRow(
                                song: song, index: index,
                                selected: index == albumSelection,
                                playing: index == player.chapterIndex,
                                isPlaying: player.isPlaying,
                                player: player,
                                accent: accent, dim: dim, foreground: foreground,
                                font: bar.fontFamily, palette: palette, highlight: rowGlide
                            ) {
                                albumSelection = index
                                player.jump(toChapter: index)
                            }
                            .id(index)
                            .cascade(index)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .onChange(of: albumSelection) { _, new in
                    withAnimation(.kLayout) { proxy.scrollTo(new, anchor: .center) }
                }
                .onAppear { proxy.scrollTo(albumSelection, anchor: .center) }
            }
        }
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .opacity
        ))
    }

    /// The library row as its own function: the `ForEach` closure above was
    /// heavy enough that the type-checker gave up on the surrounding `Group`.
    private func libraryRow(index: Int, track: MusicTrack) -> LibraryRow {
        LibraryRow(
            track: track,
            index: index,
            selected: index == librarySelection,
            playing: player.current == track,
            isPlaying: player.isPlaying,
            queued: queue.contains(track),
            songs: songBook.songs(in: track.path),
            onQueue: { _ = queue.add(track) },
            accent: accent,
            dim: dim,
            foreground: foreground,
            font: bar.fontFamily,
            palette: palette,
            highlight: rowGlide,
            onPlay: { player.play(library.tracks, startAt: index) },
            onRemove: {
                library.remove(track)
                player.remove(track)
                queue.remove(track)
            }
        )
    }

    // MARK: playlists

    /// Naming a playlist: the queue becomes a named list.
    private var namingRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.badge.plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(accent)
            TextField("Playlist name", text: $newName)
                .textFieldStyle(.plain)
                .font(.custom(bar.fontFamily, size: 12))
                .foregroundColor(foreground)
                .focused($namingFocused)
                .onSubmit { commitPlaylistName() }
                .onExitCommand { cancelNaming() }
            Text(queue.count == 1 ? "1 track" : "\(queue.count) tracks")
                .font(.custom(bar.fontFamily, size: 10))
                .foregroundColor(dim)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 9)
        .background(
            Capsule(style: .continuous)
                .fill(accent.opacity(0.1))
                .overlay(Capsule(style: .continuous).stroke(accent.opacity(0.5), lineWidth: 1.2))
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var playlistsTab: some View {
        Group {
            if let name = openedPlaylist {
                playlistDetail(name)
            } else if playlists.isEmpty {
                emptyState(
                    icon: "square.stack",
                    title: "No playlists yet",
                    subtitle: "Line tracks up in the queue, then press s to save it here."
                )
            } else {
                playlistsList
            }
        }
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .opacity
        ))
    }

    /// Inside one playlist: play from a track, or take a track out of it.
    private func playlistDetail(_ name: String) -> some View {
        let tracks = playlists.playlist(named: name)?.tracks ?? []
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.kLayout) { openedPlaylist = nil }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(dim)
                        PlaylistMosaic(tracks: tracks, accent: accent, size: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(name)
                                .font(.custom(bar.fontFamily, size: 15))
                                .foregroundColor(foreground)
                                .lineLimit(1)
                            Text(tracks.count == 1 ? "1 track" : "\(tracks.count) tracks")
                                .font(.custom(bar.fontFamily, size: 10.5))
                                .foregroundColor(foreground.opacity(0.55))
                        }
                    }
                }
                .pressBounce()

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if tracks.isEmpty {
                emptyState(
                    icon: "music.note",
                    title: "Playlist is empty",
                    subtitle: "Press a on a playlist to add the playing track, or save the queue with s."
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                                detailRow(index: index, track: track, playlist: name)
                                    .id(track.id)
                                    .cascade(index)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: trackSelection) { _, new in
                        guard tracks.indices.contains(new) else { return }
                        withAnimation(.kLayout) {
                            proxy.scrollTo(tracks[new].id, anchor: .center)
                        }
                    }
                }
            }
        }
        // Esc steps out of the playlist instead of closing the whole panel.
        .onExitCommand {
            withAnimation(.kLayout) { openedPlaylist = nil }
        }
    }

    private func detailRow(index: Int, track: MusicTrack, playlist: String) -> some View {
        let armed = index == trackSelection
        let playing = player.current == track
        return HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.custom(bar.fontFamily, size: 10))
                .foregroundColor(dim.opacity(0.7))
                .frame(width: 22, alignment: .trailing)
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06))
                if let image = ArtworkCache.shared.image(track.artworkPath) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "music.note").font(.system(size: 11)).foregroundColor(dim.opacity(0.7))
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 1) {
                Text(track.displayTitle)
                    .font(.custom(bar.fontFamily, size: 12))
                    .foregroundColor(playing ? accent : foreground)
                    .lineLimit(1)
                Text(track.displayArtist)
                    .font(.custom(bar.fontFamily, size: 10))
                    .foregroundColor(dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if playing {
                Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                    .font(.system(size: 10))
                    .foregroundColor(accent)
            }
            Button {
                playlists.remove(track, from: playlist)
                trackSelection = min(trackSelection, max(index - 1, 0))
            } label: {
                Image(systemName: "minus.circle")
                    .font(.system(size: 11))
                    .foregroundColor(dim.opacity(0.8))
            }
            .buttonStyle(.plain)
            .help("remove from playlist")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .kitCard(selected: armed, palette: palette, highlight: rowGlide, radius: 11)
        .contentShape(RoundedRectangle(cornerRadius: 11))
        .onTapGesture {
            withAnimation(.kSelect) { trackSelection = index }
            _ = activate()
        }
    }

    private var playlistsList: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(playlists.playlists.enumerated()), id: \.element.id) { index, playlist in
                            playlistRow(index: index, playlist: playlist)
                                .id(playlist.id)
                                .cascade(index)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .onChange(of: playlistsSelection) { _, new in
                    guard playlists.playlists.indices.contains(new) else { return }
                    withAnimation(.kLayout) {
                        proxy.scrollTo(playlists.playlists[new].id, anchor: .center)
                    }
                }
            }
        }
    }

    private func playlistRow(index: Int, playlist: Playlist) -> some View {
        let armed = index == playlistsSelection
        let playing: Bool = {
            guard let current = player.current else { return false }
            return playlist.tracks.contains(current)
        }()
        return HStack(spacing: 12) {
            PlaylistMosaic(tracks: playlist.tracks, accent: accent, size: 46)
                .overlay(alignment: .bottomTrailing) {
                    if playing {
                        Equaliser(playing: player.isPlaying, color: accent)
                            .scaleEffect(0.7)
                            .padding(3)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                            .offset(x: 6, y: 6)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                    .font(.custom(bar.fontFamily, size: 13.5))
                    .foregroundColor(foreground)
                    .lineLimit(1)
                Text(playlist.subtitle)
                    .font(.custom(bar.fontFamily, size: 10))
                    .foregroundColor(dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text("\(playlist.count)")
                .font(.custom(bar.fontFamily, size: 10))
                .foregroundColor(dim)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(dim.opacity(0.6))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .kitCard(selected: armed, palette: palette, highlight: rowGlide)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture {
            withAnimation(.kSelect) { playlistsSelection = index }
            _ = activate()
        }
    }

    private var queueTab: some View {
        Group {
            if queue.tracks.isEmpty {
                emptyState(
                    icon: "list.bullet",
                    title: "Queue is empty",
                    subtitle: "Press a on a library track to line it up for later."
                )
            } else {
                queueList
            }
        }
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .opacity
        ))
    }

    private var queueList: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4) { queueRows }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                }
                .onChange(of: queueSelection) { _, new in
                    guard queue.tracks.indices.contains(new) else { return }
                    withAnimation(.kLayout) {
                        proxy.scrollTo(queue.tracks[new].id, anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var queueRows: some View {
        ForEach(Array(queue.tracks.enumerated()), id: \.element.id) { index, track in
            QueueRow(
                track: track,
                index: index,
                selected: index == queueSelection,
                playing: player.current == track,
                accent: accent,
                dim: dim,
                foreground: foreground,
                font: bar.fontFamily,
                palette: palette,
                highlight: rowGlide,
                onPlay: { player.play(queue.tracks, startAt: index) },
                onRemove: { removeFromQueue(track) },
                onMove: { delta in shiftQueue(index, by: delta) }
            )
            .id(track.id)
            .cascade(index)
        }
    }

    // MARK: queue

    private func playQueue() {
        guard !queue.tracks.isEmpty else { return }
        player.play(queue.tracks, startAt: min(queueSelection, queue.tracks.count - 1))
    }

    private func removeFromQueue(_ track: MusicTrack) {
        queue.remove(track)
        queueSelection = min(queueSelection, max(queue.count - 1, 0))
    }

    private func shiftQueue(_ index: Int, by delta: Int) {
        guard queue.tracks.indices.contains(index) else { return }
        queue.move(index, by: delta)
        queueSelection = min(max(index + delta, 0), max(queue.count - 1, 0))
    }

    /// `a` — line the armed library track up for later.
    private func addArmedToQueue() -> KeyPress.Result {
        guard tab == .library, library.tracks.indices.contains(librarySelection) else { return .ignored }
        queue.add(library.tracks[librarySelection])
        return .handled
    }

    /// `x` — take the armed song back out.
    private func removeArmedFromQueue() -> KeyPress.Result {
        guard tab == .queue, queue.tracks.indices.contains(queueSelection) else { return .ignored }
        removeFromQueue(queue.tracks[queueSelection])
        return .handled
    }

    /// `J`/`K` — slide the armed song down or up the queue.
    private func shiftArmedInQueue(_ delta: Int) -> KeyPress.Result {
        guard tab == .queue, queue.tracks.indices.contains(queueSelection) else { return .ignored }
        shiftQueue(queueSelection, by: delta)
        return .handled
    }

    /// `h`/`l` — walk the tabs.
    private func shiftTab(_ delta: Int) -> KeyPress.Result {
        // Inside a playlist, `h` steps back to the list rather than the previous tab.
        if openedPlaylist != nil {
            guard delta < 0 else { return .handled }
            withAnimation(.kLayout) { openedPlaylist = nil }
            return .handled
        }
        let all = visibleTabs
        guard let current = all.firstIndex(of: tab) else { return .ignored }
        let next = min(max(current + delta, 0), all.count - 1)
        guard next != current else { return .handled }
        withAnimation(.kLayout) { tab = all[next] }
        return .handled
    }

    /// `/` — hand the keyboard to the search field, opening that tab if needed.
    private func focusSearch() -> KeyPress.Result {
        if tab != .search {
            withAnimation(.kLayout) { tab = .search }
            focusedField = true
        } else {
            tabChanged(to: .search)
        }
        return .handled
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        KitEmpty(icon: icon, title: title, detail: subtitle, palette: palette)
            .transition(.opacity)
    }
}

// MARK: - rows

private extension Array {
    /// Nil instead of trapping when a list shrinks under an armed index.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

private struct SearchRow: View {
    let result: MusicSearchResult
    let job: MusicDownloadJob?
    let selected: Bool
    let accent: Color
    let dim: Color
    let foreground: Color
    let font: String
    let palette: KitPalette
    let highlight: Namespace.ID
    let existing: Bool
    let onDownload: () -> Void

    @State private var hovering = false

    private var state: MusicDownloadJob.State? { job?.state }

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                    .font(.custom(font, size: 12))
                    .foregroundColor(foreground)
                    .lineLimit(1)
                Text(result.channel.isEmpty ? "YouTube" : result.channel)
                    .font(.custom(font, size: 10))
                    .foregroundColor(dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if result.duration > 0 {
                Text(MusicTrack.clock(result.duration))
                    .font(.custom(font, size: 10))
                    .foregroundColor(dim)
                    .monospacedDigit()
            }
            trailing
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .kitCard(selected: selected, hovered: hovering, palette: palette, highlight: highlight)
        .onHover { hovering = $0 }
    }

    private var thumbnail: some View {
        AsyncImage(url: result.thumbnailURL.flatMap(URL.init(string:)),
                   transaction: Transaction(animation: Motion.reduced ? nil : .easeOut(duration: 0.3))) { phase in
            ZStack {
                Rectangle().fill(Color.white.opacity(0.06))
                if let image = phase.image {
                    image.resizable().aspectRatio(contentMode: .fill).transition(.opacity)
                }
            }
        }
        .frame(width: 62, height: 35)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private var trailing: some View {
        switch state {
        case .downloading:
            HStack(spacing: 6) {
                KitSpinner(palette: palette, size: 12)
                Text("\(Int((job?.progress ?? 0) * 100))%")
                    .font(.custom(font, size: 10))
                    .foregroundColor(accent)
                    .monospacedDigit()
            }
            .frame(width: 72, alignment: .trailing)
        case .done:
            Label("Saved", systemImage: "checkmark.circle.fill")
                .labelStyle(.iconOnly)
                .foregroundColor(accent)
                .frame(width: 72, alignment: .trailing)
        case .failed:
            Image(systemName: "exclamationmark.triangle")
                .foregroundColor(.orange)
                .frame(width: 72, alignment: .trailing)
        case .queued, .none:
            Button(action: onDownload) {
                HStack(spacing: 4) {
                    Image(systemName: existing ? "arrow.down.circle" : "arrow.down.circle.fill")
                    Text(existing ? "Again" : "Get")
                }
                .font(.custom(font, size: 11))
                .foregroundColor(accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(accent.opacity(0.16)))
            }
            .buttonStyle(.plain)
            .frame(width: 72, alignment: .trailing)
        }
    }
}

private struct LibraryRow: View {
    let track: MusicTrack
    let index: Int
    let selected: Bool
    let playing: Bool
    let isPlaying: Bool
    let queued: Bool
    /// How many songs it holds, when it's a full album.
    let songs: Int?
    let onQueue: () -> Void
    let accent: Color
    let dim: Color
    let foreground: Color
    let font: String
    let palette: KitPalette
    let highlight: Namespace.ID
    let onPlay: () -> Void
    let onRemove: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if let image = ArtworkCache.shared.image(track.artworkPath) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(Color.white.opacity(0.06))
                    Image(systemName: "music.note")
                        .font(.system(size: 12))
                        .foregroundColor(dim.opacity(0.7))
                }
            }
            .frame(width: 34, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .bottomTrailing) {
                if playing {
                    Equaliser(playing: isPlaying, color: accent)
                        .scaleEffect(0.7)
                        .offset(x: 6, y: 6)
                }
            }

            Text("\(index + 1)")
                .font(.custom(font, size: 10))
                .foregroundColor(dim.opacity(0.7))
                .monospacedDigit()
                .frame(width: 18, alignment: .trailing)

            VStack(alignment: .leading, spacing: 1) {
                Text(track.displayTitle)
                    .font(.custom(font, size: 12))
                    .foregroundColor(playing ? accent : foreground)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(track.displayArtist)
                        .font(.custom(font, size: 10))
                        .foregroundColor(dim)
                        .lineLimit(1)
                    if let songs {
                        HStack(spacing: 3) {
                            Image(systemName: "opticaldisc").font(.system(size: 7.5, weight: .semibold))
                            Text("\(songs) songs").font(.custom(font, size: 9))
                        }
                        .foregroundColor(accent.opacity(0.9))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(accent.opacity(0.13)))
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .animation(.kBouncy, value: songs)
            }
            Spacer(minLength: 0)
            Button(action: onQueue) {
                Image(systemName: queued ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 12))
                    .foregroundColor(queued ? accent : dim)
            }
            .buttonStyle(.plain)
            .opacity(hovering || queued ? 1 : 0)
            if hovering {
                Button(action: onRemove) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundColor(dim)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
            Text(MusicTrack.clock(track.duration))
                .font(.custom(font, size: 10))
                .foregroundColor(dim)
                .monospacedDigit()
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .overlay(alignment: .leading) {
            if playing {
                Capsule()
                    .fill(accent)
                    .frame(width: 3)
                    .padding(.vertical, 9)
                    .shadow(color: accent.opacity(0.7), radius: 4)
                    .transition(.scale)
            }
        }
        .kitCard(selected: selected, hovered: hovering, palette: palette, highlight: highlight, radius: 12)
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
        .onHover { hovering = $0 }
        .animation(.kLayout, value: playing)
    }
}

/// Keeps the Album tab in step with the player: it closes when the playing
/// track has no songs inside, and its armed row follows the playing song.
private struct AlbumFollower: ViewModifier {
    @ObservedObject var player: MusicPlayer
    @Binding var tab: MusicPanelView.Tab
    @Binding var selection: Int

    func body(content: Content) -> some View {
        content
            .onChange(of: player.chapters.isEmpty) { _, empty in
                if empty, tab == .album { withAnimation(.kLayout) { tab = .library } }
            }
            .onChange(of: player.chapterIndex) { _, at in
                if let at, tab == .album { withAnimation(.kLayout) { selection = at } }
            }
    }
}

/// One song of a full album: its number (an equaliser while it plays), its
/// name, where it starts and how long it runs. The playing one fills from the
/// left as it plays.
private struct AlbumSongRow: View {
    let song: MusicChapter
    let index: Int
    let selected: Bool
    let playing: Bool
    let isPlaying: Bool
    @ObservedObject var player: MusicPlayer
    let accent: Color
    let dim: Color
    let foreground: Color
    let font: String
    let palette: KitPalette
    let highlight: Namespace.ID
    let onPlay: () -> Void

    @State private var hovering = false

    private var through: Double {
        guard playing, song.length > 0 else { return 0 }
        return min(1, max(0, (player.position - song.start) / song.length))
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if playing {
                    Equaliser(playing: isPlaying, color: accent)
                } else {
                    Text("\(index + 1)")
                        .font(.custom(font, size: 11))
                        .foregroundColor(dim.opacity(0.8))
                        .monospacedDigit()
                }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .font(.custom(font, size: 12.5).weight(playing ? .semibold : .regular))
                    .foregroundColor(playing ? accent : foreground)
                    .lineLimit(1)
                if playing {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(dim.opacity(0.2))
                            Capsule()
                                .fill(LinearGradient(colors: [accent.opacity(0.7), accent], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(3, geo.size.width * through))
                                .shadow(color: accent.opacity(0.6), radius: 3)
                                .animation(.linear(duration: 0.5), value: through)
                        }
                    }
                    .frame(height: 2.5)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            Spacer(minLength: 0)
            Text(MusicTrack.clock(song.start))
                .font(.custom(font, size: 10))
                .foregroundColor(dim.opacity(0.6))
                .monospacedDigit()
            Text(MusicTrack.clock(song.length))
                .font(.custom(font, size: 10.5))
                .foregroundColor(playing ? accent : dim)
                .monospacedDigit()
                .frame(minWidth: 34, alignment: .trailing)
        }
        .padding(.vertical, playing ? 9 : 7)
        .padding(.horizontal, 10)
        .background {
            if playing {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [accent.opacity(0.16), accent.opacity(0.04)], startPoint: .leading, endPoint: .trailing))
            }
        }
        .kitCard(selected: selected, hovered: hovering, palette: palette, highlight: highlight, radius: 12)
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
        .onHover { hovering = $0 }
        .animation(.kLayout, value: playing)
    }
}

/// A queued song: the same shape as a library row, with the controls a running
/// order wants — nudge it up or down, or take it out.
private struct QueueRow: View {
    let track: MusicTrack
    let index: Int
    let selected: Bool
    let playing: Bool
    let accent: Color
    let dim: Color
    let foreground: Color
    let font: String
    let palette: KitPalette
    let highlight: Namespace.ID
    let onPlay: () -> Void
    let onRemove: () -> Void
    let onMove: (Int) -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if let image = ArtworkCache.shared.image(track.artworkPath) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(Color.white.opacity(0.06))
                    Image(systemName: "music.note")
                        .font(.system(size: 12))
                        .foregroundColor(dim.opacity(0.7))
                }
            }
            .frame(width: 34, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            Text("\(index + 1)")
                .font(.custom(font, size: 10))
                .foregroundColor(dim.opacity(0.7))
                .monospacedDigit()
                .frame(width: 18, alignment: .trailing)

            VStack(alignment: .leading, spacing: 1) {
                Text(track.displayTitle)
                    .font(.custom(font, size: 12))
                    .foregroundColor(playing ? accent : foreground)
                    .lineLimit(1)
                Text(track.displayArtist)
                    .font(.custom(font, size: 10))
                    .foregroundColor(dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)

            if hovering {
                HStack(spacing: 8) {
                    control("chevron.up") { onMove(-1) }
                    control("chevron.down") { onMove(1) }
                    control("xmark") { onRemove() }
                }
                .transition(.opacity)
            }
            Text(MusicTrack.clock(track.duration))
                .font(.custom(font, size: 10))
                .foregroundColor(dim)
                .monospacedDigit()
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .overlay(alignment: .leading) {
            if playing {
                Capsule()
                    .fill(accent)
                    .frame(width: 3)
                    .padding(.vertical, 9)
                    .shadow(color: accent.opacity(0.7), radius: 4)
            }
        }
        .kitCard(selected: selected, hovered: hovering, palette: palette, highlight: highlight, radius: 12)
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
        .onHover { hovering = $0 }
    }

    private func control(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(dim)
        }
        .buttonStyle(.plain)
    }
}

/// A small bouncing-bars indicator, so it is obvious when something is playing.
struct Equaliser: View {
    var playing: Bool
    var color: Color

    @State private var phase = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .fill(color)
                    .frame(width: 2.5, height: playing ? (phase ? high(index) : low(index)) : 3)
            }
        }
        .frame(height: 14, alignment: .bottom)
        .onAppear { restart() }
        .onChange(of: playing) { _, _ in restart() }
    }

    private func restart() {
        phase = false
        guard playing else { return }
        withAnimation(.easeInOut(duration: 0.42).repeatForever(autoreverses: true)) {
            phase = true
        }
    }

    private func high(_ index: Int) -> CGFloat { [6, 14, 9, 12][index % 4] }
    private func low(_ index: Int) -> CGFloat { [3, 5, 4, 6][index % 4] }
}

/// The panel's keyboard, kept out of the panel's body so the type checker has an
/// easier time of it.
///
/// Up and down walk the armed row (and keep walking while held), left and right
/// change tabs like `h`/`l`, return acts on the row (play, or download), and
/// holding command turns the arrows into transport — volume on up/down, seek on
/// left/right. Space plays or pauses unless the search field has the keyboard.
private struct MusicKeys: ViewModifier {
    let move: (Int) -> KeyPress.Result
    let shiftTab: (Int) -> KeyPress.Result
    let activate: () -> KeyPress.Result
    let togglePlay: () -> Void
    let seek: (Double) -> Void
    let volume: (Double) -> Void
    let fieldFocused: Bool

    func body(content: Content) -> some View {
        content
            .onKeyPress(.upArrow, phases: .held) { press in
                typed { press.modifiers.contains(.command) ? nudge { volume(0.05) } : move(-1) }
            }
            .onKeyPress(.downArrow, phases: .held) { press in
                typed { press.modifiers.contains(.command) ? nudge { volume(-0.05) } : move(1) }
            }
            .onKeyPress(.leftArrow, phases: .held) { press in
                typed { arrow(press, seeking: -5, tab: -1) }
            }
            .onKeyPress(.rightArrow, phases: .held) { press in
                typed { arrow(press, seeking: 5, tab: 1) }
            }
            .onKeyPressOnce(.return, passThrough: fieldFocused) { activate() }
            .onKeyPressOnce(.space, passThrough: fieldFocused) {
                togglePlay()
                return .handled
            }
    }

    /// A text field with the keyboard (the search box, or the playlist name)
    /// gets every key: Enter submits the field, arrows move its caret, and the
    /// transport must not act on them.
    private func typed(_ action: () -> KeyPress.Result) -> KeyPress.Result {
        fieldFocused ? .ignored : action()
    }

    private func nudge(_ action: () -> Void) -> KeyPress.Result {
        action()
        return .handled
    }

    /// Left/right: seek while command is held (and keeps seeking while the key
    /// is), otherwise one tab per press.
    private func arrow(_ press: KeyPress, seeking by: Double, tab: Int) -> KeyPress.Result {
        if press.modifiers.contains(.command) { return nudge { seek(by) } }
        return press.phase == .down ? shiftTab(tab) : .handled
    }
}

/// Keeps the keyboard on the panel.
///
/// The claim made when the panel appears can land before its window is key,
/// and SwiftUI then drops it quietly — every key beeps until the panel
/// closes. So claim it again whenever the window takes the keyboard or a key
/// goes unclaimed, and take it back whenever it leaves for anywhere but one
/// of the panel's fields.
private struct MusicFocusKeeper: ViewModifier {
    let panelFocused: FocusState<Bool>.Binding
    /// Read when it is needed, not when the view was built: the field taking
    /// focus is exactly the moment the panel loses it.
    let typing: () -> Bool
    let refocus: () -> Void

    func body(content: Content) -> some View {
        content
            .onPanelKey { if !typing() { refocus() } }
            .onChange(of: panelFocused.wrappedValue) { _, focused in
                guard !focused else { return }
                DispatchQueue.main.async {
                    if !panelFocused.wrappedValue && !typing() { panelFocused.wrappedValue = true }
                }
            }
    }
}

/// The letters the music panel adds on top of plain movement: the tabs on
/// `h`/`l`, and the queue on `a`/`x`/`J`/`K`. All of them stand down while the
/// search field has the keyboard, where they are just letters.
private struct MusicLetterKeys: ViewModifier {
    let shiftTab: (Int) -> KeyPress.Result
    let addToQueue: () -> KeyPress.Result
    let removeFromQueue: () -> KeyPress.Result
    let savePlaylist: () -> KeyPress.Result
    let playPlaylist: () -> KeyPress.Result
    let moveInQueue: (Int) -> KeyPress.Result
    let fieldFocused: Bool

    func body(content: Content) -> some View {
        content
            .onKeyPressOnce("h", passThrough: fieldFocused) { shiftTab(-1) }
            .onKeyPressOnce("l", passThrough: fieldFocused) { shiftTab(1) }
            .onKeyPressOnce("a", passThrough: fieldFocused, action: addToQueue)
            .onKeyPressOnce("x", passThrough: fieldFocused, action: removeFromQueue)
            .onKeyPressOnce("s", passThrough: fieldFocused, action: savePlaylist)
            .onKeyPressOnce("p", passThrough: fieldFocused, action: playPlaylist)
            .onKeyPress("J", phases: .held) { _ in shove(1) }
            .onKeyPress("K", phases: .held) { _ in shove(-1) }
    }

    /// `J`/`K` keep carrying the row while held; off the queue tab they are
    /// quietly nothing.
    private func shove(_ by: Int) -> KeyPress.Result {
        guard !fieldFocused else { return .ignored }
        _ = moveInQueue(by)
        return .handled
    }
}

/// A playlist's cover: the first four distinct covers in a 2×2 grid, or one
/// cover, or a tinted tile when it has none.
struct PlaylistMosaic: View {
    let tracks: [MusicTrack]
    let accent: Color
    let size: CGFloat

    private var covers: [NSImage] {
        var seen = Set<String>()
        var images: [NSImage] = []
        for track in tracks {
            guard let path = track.artworkPath, !seen.contains(path),
                  let image = ArtworkCache.shared.image(path) else { continue }
            seen.insert(path)
            images.append(image)
            if images.count == 4 { break }
        }
        return images
    }

    var body: some View {
        let covers = self.covers
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(LinearGradient(colors: [accent.opacity(0.4), accent.opacity(0.12)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            if covers.count >= 4 {
                let half = size / 2
                VStack(spacing: 0) {
                    HStack(spacing: 0) { cell(covers[0], half); cell(covers[1], half) }
                    HStack(spacing: 0) { cell(covers[2], half); cell(covers[3], half) }
                }
            } else if let first = covers.first {
                cell(first, size)
            } else {
                Image(systemName: "square.stack.fill")
                    .font(.system(size: size * 0.36))
                    .foregroundColor(.white.opacity(0.8))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
    }

    private func cell(_ image: NSImage, _ side: CGFloat) -> some View {
        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            .frame(width: side, height: side).clipped()
    }
}

// MARK: - lyrics

/// Off the Lyrics tab when the song changes to one without words.
private struct LyricsFollower: ViewModifier {
    @ObservedObject var lyrics: MusicLyrics
    @Binding var tab: MusicPanelView.Tab

    func body(content: Content) -> some View {
        content.onChange(of: lyrics.lyrics == nil) { _, none in
            if none, tab == .lyrics { withAnimation(.kLayout) { tab = .library } }
        }
    }
}

/// Which line of the lyrics is being sung, checked twenty times a second
/// while the tab is open and published only when it changes.
final class LyricsClock: ObservableObject {
    @Published private(set) var current: Int?
    private var timer: Timer?

    /// Stand still at one line (a picture of the tab, not a song playing).
    func pin(_ line: Int?) {
        stop()
        current = line
    }

    func start(_ lyrics: Lyrics, player: MusicPlayer) {
        stop()
        guard lyrics.synced else { return }
        let tick = { [weak self, weak player] in
            guard let self, let player else { return }
            let now = lyrics.line(at: player.livePosition() - lyrics.offset)
            if now != self.current { self.current = now }
        }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in tick() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

/// The song's words. Synced, the line being sung is lit in the theme's
/// colours and kept in view, those sung fade back and those to come wait a
/// little dimmer; a click (or ⏎ on the armed line) sings from there. Plain,
/// they're simply there to read.
struct LyricsTabView: View {
    let lyrics: Lyrics
    @ObservedObject var player: MusicPlayer
    @Binding var armed: Int
    /// When a line was last armed by hand: the view leaves the song alone a
    /// few seconds after.
    let browsedAt: Date
    let accent: Color
    let highlight: Color
    let foreground: Color
    let dim: Color
    let font: String
    let onSeek: () -> Void
    /// Seconds into the song to stand still at, for a picture of the tab.
    var pinned: Double?
    @StateObject private var clock = LyricsClock()

    private var browsing: Bool { Date().timeIntervalSince(browsedAt) < 4 }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 13) {
                    ForEach(lyrics.lines) { line in
                        row(line)
                            .id(line.id)
                            .contentShape(Rectangle())
                            .onTapGesture { seek(line) }
                    }
                }
                .padding(.leading, 28)
                .padding(.trailing, 70)
                .padding(.vertical, 120)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // the lines fade in and out at the top and the foot
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .black, location: 0.16),
                .init(color: .black, location: 0.84), .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom))
            .onAppear {
                if let pinned { clock.pin(lyrics.line(at: pinned)) } else { clock.start(lyrics, player: player) }
                if let now = clock.current { armed = now }
                proxy.scrollTo(clock.current ?? armed, anchor: UnitPoint(x: 0, y: 0.38))
            }
            .onDisappear { clock.stop() }
            .onChange(of: lyrics) { _, new in clock.start(new, player: player) }
            .onChange(of: clock.current) { _, now in
                guard let now, !browsing else { return }
                armed = now
                withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) {
                    proxy.scrollTo(now, anchor: UnitPoint(x: 0, y: 0.38))
                }
            }
            .onChange(of: armed) { _, at in
                guard browsing else { return }
                withAnimation(.kSelect) { proxy.scrollTo(at, anchor: .center) }
            }
        }
    }

    @ViewBuilder
    private func row(_ line: LyricLine) -> some View {
        let singing = line.id == clock.current
        let sung = lyrics.synced && (clock.current.map { line.id < $0 } ?? false)
        let gap = line.text.isEmpty
        Text(gap ? "♪" : line.text)
            .font(.custom(font, size: gap ? 13 : 16.5).weight(singing ? .bold : .medium))
            .foregroundStyle(singing
                ? AnyShapeStyle(LinearGradient(colors: [accent, highlight], startPoint: .leading, endPoint: .trailing))
                : AnyShapeStyle(lyrics.synced ? (sung ? dim.opacity(0.55) : foreground.opacity(0.62)) : foreground.opacity(0.86)))
            .shadow(color: singing ? accent.opacity(0.55) : .clear, radius: 10)
            .fixedSize(horizontal: false, vertical: true)
            .scaleEffect(singing ? 1.1 : 1, anchor: .leading)
            .padding(.vertical, 3)
            .padding(.horizontal, 8)
            .background {
                // the line armed by hand, when it isn't the one being sung
                if line.id == armed && browsing && !singing {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07))
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.72), value: singing)
    }

    private func seek(_ line: LyricLine) {
        guard let time = line.time else { return }
        player.seek(toSeconds: time + lyrics.offset)
        armed = line.id
        onSeek()
    }
}

/// A picture of the lyrics tab partway through a song, for checking how it
/// looks without playing anything (`kshell --render-lyrics`).
public enum LyricsPicture {
    public static func render(to file: URL, song text: String, at seconds: Double) -> Bool {
        let (artist, title) = MusicLyrics.split(text, fallbackArtist: "")
        let song = MusicLyrics.Song(title: title, artist: artist, album: "", duration: 0, offset: 0,
                                    file: nil, key: "cli:" + text + "|0")
        var found: Lyrics?
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            found = await MusicLyrics.find(song)
            done.signal()
        }
        while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        guard let lyrics = found else { return false }
        let config = ConfigLoader().config
        let theme = config.theme
        let tab = LyricsTabView(
            lyrics: lyrics, player: MusicPlayer.shared, armed: .constant(0), browsedAt: .distantPast,
            accent: theme.accent?.color ?? .white, highlight: theme.highlight?.color ?? .white,
            foreground: theme.foreground?.color ?? .white, dim: theme.dim?.color ?? .gray,
            font: config.bar.fontFamily, onSeek: {}, pinned: seconds
        )
        let view = tab
            .frame(width: 760, height: 520)
            .background(Color(red: 0.06, green: 0.07, blue: 0.1))
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 760, height: 520)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        for _ in 0..<10 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let data = rep.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) else { return false }
        return (try? data.write(to: file)) != nil
    }
}

/// Pictures of the bar's lyric line partway through a line of made-up words
/// (`kshell --render-bar-lyric`): the player is read where it stands, and the
/// line placed so it's `progress` of the way through.
public enum BarLyricPicture {
    public static func render(to file: URL, progress: [Double]) -> Bool {
        let config = ConfigLoader().config
        let text = "a long made-up line of words to see the window follow along as it is sung"
        let singing = Double(text.count) / 13
        let now = MusicPlayer.shared.livePosition()
        let rows = progress.map { p in
            let line = BarLyrics.Current(index: 0, text: text, start: now - p * singing, end: now + 30, offset: 0)
            return LyricTicker(current: line, font: .custom(config.bar.fontFamily, size: config.bar.fontSize),
                               colour: config.theme.highlight?.color ?? .white,
                               accent: config.theme.accent?.color ?? .accentColor, width: 250)
                .frame(width: 290, height: 30)
        }
        let view = VStack(alignment: .leading, spacing: 6) { ForEach(Array(rows.enumerated()), id: \.offset) { $0.element } }
            .padding(10)
            .background(Color(red: 0.08, green: 0.09, blue: 0.13))
        let size = NSSize(width: 310, height: CGFloat(progress.count) * 36 + 20)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        for _ in 0..<6 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let data = rep.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) else { return false }
        return (try? data.write(to: file)) != nil
    }
}
