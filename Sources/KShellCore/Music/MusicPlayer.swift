import AVFoundation
import AppKit
import Foundation
import MediaPlayer

/// Plays the library from inside kshell, through AVFoundation.
///
/// This is what replaces termusic: music plays in this process, so kshell knows
/// exactly what is playing — the media centre, the bar's widget and this panel
/// all read the same state, with real position, seeking and volume.
///
/// Playback goes through an `AVAudioEngine` rather than an `AVAudioPlayer`
/// because the engine's mixer can be tapped: that copy of the mix is what feeds
/// the desktop visualiser, with no permissions and no capture device.
///
/// State is also mirrored into a small JSON file so the bar's shell-script
/// widgets (separate processes) can show it.
public final class MusicPlayer: NSObject, ObservableObject {
    /// What happens when a track ends.
    public enum RepeatMode: String, CaseIterable, Sendable {
        /// Stop after the last track of the queue.
        case off
        /// Wrap round to the first track.
        case all
        /// Play the same track again.
        case one

        public var symbol: String {
            self == .one ? "repeat.1" : "repeat"
        }

        public var label: String {
            switch self {
            case .off: return "repeat off"
            case .all: return "repeat all"
            case .one: return "repeat one"
            }
        }
    }

    public static let shared = MusicPlayer()

    @Published public private(set) var current: MusicTrack?
    /// The songs inside the current track — a full-album video's chapters —
    /// or none.
    @Published public private(set) var chapters: [MusicChapter] = []
    /// Which of them is playing.
    @Published public private(set) var chapterIndex: Int?
    @Published public private(set) var queue: [MusicTrack] = []
    @Published public private(set) var isPlaying = false
    @Published public private(set) var position: Double = 0
    @Published public private(set) var duration: Double = 0

    @Published public var volume: Double = 0.8 {
        didSet { node.volume = Float(min(max(volume, 0), 1)) }
    }

    /// A short history, so "previous" can step back through what was played.
    @Published public private(set) var history: [MusicTrack] = []

    /// Repeat behaviour, remembered across launches. Defaults to `.all` because
    /// that is what the player always did — a queue that runs out mid-session
    /// was more annoying than one that loops.
    @Published public private(set) var repeatMode: RepeatMode = RepeatMode(
        rawValue: UserDefaults.standard.string(forKey: "music_repeat_mode_v1") ?? ""
    ) ?? .all {
        didSet {
            UserDefaults.standard.set(repeatMode.rawValue, forKey: "music_repeat_mode_v1")
        }
    }

    /// off → all → one → off.
    public func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    public func setRepeat(_ mode: RepeatMode) {
        repeatMode = mode
    }

    /// Play the queue in a random order, remembered across launches. The queue
    /// itself keeps its order; only the walk through it is shuffled, so turning
    /// shuffle off carries on from the same song in the listed order.
    @Published public private(set) var shuffle = UserDefaults.standard.bool(forKey: "music_shuffle_v1") {
        didSet {
            UserDefaults.standard.set(shuffle, forKey: "music_shuffle_v1")
            reorder()
        }
    }

    public func toggleShuffle() { shuffle.toggle() }

    /// The order the queue is walked in: queue indices, the current one first
    /// when shuffled.
    private var order: [Int] = []

    private func reorder() {
        let all = Array(queue.indices)
        guard shuffle, !all.isEmpty else {
            order = all
            return
        }
        order = [index] + all.filter { $0 != index }.shuffled()
    }

    /// The song after this one, as next would play it.
    public var upNext: MusicTrack? {
        guard queue.count > 1, let at = order.firstIndex(of: index) else { return nil }
        let next = at + 1 < order.count ? order[at + 1] : (repeatMode == .off ? nil : order[0])
        return next.map { queue[$0] }
    }

    /// Live bands for the desktop visualiser.
    public let spectrum = AudioSpectrum()
    /// Whether anyone is watching the spectrum. With the visualiser switched off
    /// the analyser stays idle rather than FFT-ing into the void.
    public var spectrumWanted = true {
        didSet { refreshSpectrum() }
    }
    /// The music panel draws the spectrum too, so it switches the analyser on
    /// while it is open even with the desktop visualiser off.
    public var spectrumWatched = false {
        didSet { refreshSpectrum() }
    }

    private var wantsSpectrum: Bool { spectrumWanted || spectrumWatched }

    private func refreshSpectrum() {
        if isPlaying { spectrum.isEnabled = wantsSpectrum }
    }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var file: AVAudioFile?
    /// Frame the current segment started at, for position and seeking.
    private var seekFrame: AVAudioFramePosition = 0
    /// Bumped on every (re)schedule, so a `stop()`'s completion callback — which
    /// fires immediately and unconditionally — can't look like a track ending.
    private var scheduleToken = 0
    private var engineReady = false
    /// The format the node is currently connected with, so the graph is only
    /// rebuilt when it actually has to be.
    private var connectedFormat: AVAudioFormat?
    /// How many tracks in a row have failed to start; bounds the skip loop.
    private var consecutiveFailures = 0
    private var ticker: DispatchSourceTimer?
    private var index = 0
    private var artworkCache: [String: String] = [:]

    public var hasTrack: Bool { current != nil }

    /// The song playing inside an album, if the track has songs.
    public var chapter: MusicChapter? {
        guard current != nil, let chapterIndex, chapters.indices.contains(chapterIndex) else { return nil }
        return chapters[chapterIndex]
    }

    /// The song after this one inside the album.
    public var nextChapter: MusicChapter? {
        guard let chapterIndex, chapters.indices.contains(chapterIndex + 1) else { return nil }
        return chapters[chapterIndex + 1]
    }

    /// What to call what's playing: the song inside the album, or the track.
    public var playingTitle: String? { chapter?.title ?? current?.displayTitle }

    /// Supplies the library when a transport command arrives with nothing
    /// loaded — so a media key from cold starts the music rather than doing
    /// nothing. Set by the controller, which owns the library.
    public var libraryProvider: (() -> [MusicTrack])?

    public var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    /// Where playback is this instant. `position` is only published twice a
    /// second; a view redrawing every frame asks this instead, so a progress
    /// line glides rather than stepping.
    public func livePosition() -> Double {
        guard isPlaying, let file else { return position }
        return currentPosition(of: file)
    }

    /// What the media monitor should show, or nil when nothing is loaded.
    public func mediaState() -> MediaState? {
        guard let current else { return nil }
        return MediaState(
            source: "kshell",
            title: chapter?.title ?? current.displayTitle,
            artist: current.displayArtist,
            album: chapter == nil ? current.album : current.displayTitle,
            state: isPlaying ? "playing" : "paused",
            position: position,
            duration: duration,
            artworkPath: current.artworkPath
        )
    }

    private override init() {
        super.init()
        engine.attach(node)
        registerRemoteCommands()
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            self?.engineConfigurationChanged()
        }
    }

    /// Point the player node at a file and make sure the engine is running.
    ///
    /// The graph is only rebuilt when the file's format actually changes — a
    /// track with a different sample rate or channel count — because tearing it
    /// down on every track is what left the engine momentarily stopped, and
    /// `AVAudioPlayerNode.play()` *raises* (rather than throws) if the engine
    /// isn't running, which used to abort the whole shell.
    private func startEngine(with file: AVAudioFile) throws {
        let format = file.processingFormat
        if connectedFormat != format {
            if engine.isRunning { engine.pause() }
            engine.disconnectNodeOutput(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            connectedFormat = format
            engine.prepare()
        }
        if !engine.isRunning { try engine.start() }
        guard !engineReady else { return }
        engineReady = true
        // The tap survives stop/start — and a configuration change, which
        // clears `engineReady` and brings us back here. Installing a second
        // one raises an Objective-C exception that took the whole shell down
        // whenever the output device changed mid-song.
        engine.mainMixerNode.removeTap(onBus: 0)
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 512, format: nil) { [weak self] buffer, _ in
            self?.spectrum.process(buffer)
        }
    }

    /// A device change (headphones, a display with speakers) invalidates the
    /// running graph. Rebuild it around whatever is playing rather than letting
    /// the next `play()` raise.
    private func engineConfigurationChanged() {
        connectedFormat = nil
        engineReady = false
        guard isPlaying, let file else { return }
        do {
            try startEngine(with: file)
            schedule(from: seekFrame)
            node.play()
        } catch {
            // Leave it stopped; the next transport press will try again.
            isPlaying = false
            spectrum.isEnabled = false
            writeSidecar()
        }
    }

    /// Register with the system's now-playing centre: this is what makes the
    /// media keys, Control Centre and headphone controls drive kshell.
    private func registerRemoteCommands() {
        let centre = MPRemoteCommandCenter.shared()
        centre.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }
        centre.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        centre.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.toggle()
            return .success
        }
        centre.nextTrackCommand.addTarget { [weak self] _ in
            self?.next()
            return .success
        }
        centre.previousTrackCommand.addTarget { [weak self] _ in
            self?.previous()
            return .success
        }
        centre.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.seek(toSeconds: event.positionTime)
            return .success
        }
    }

    /// Publish to the system, so the media keys and the Control Centre panel
    /// follow this player rather than whatever was playing before.
    /// The cover for the system's now-playing info, made once per track:
    /// re-reading and re-encoding it on every update was most of what playback
    /// cost the shell.
    private var nowPlayingArtwork: (path: String, artwork: MPMediaItemArtwork)?

    private func artwork(for path: String?) -> MPMediaItemArtwork? {
        guard let path else { return nil }
        if let cached = nowPlayingArtwork, cached.path == path { return cached.artwork }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        nowPlayingArtwork = (path, artwork)
        return artwork
    }

    private func publishNowPlaying() {
        let centre = MPNowPlayingInfoCenter.default()
        guard let current else {
            centre.nowPlayingInfo = nil
            centre.playbackState = .stopped
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: chapter?.title ?? current.displayTitle,
            MPMediaItemPropertyArtist: current.displayArtist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if chapter != nil {
            info[MPMediaItemPropertyAlbumTitle] = current.displayTitle
        } else if !current.album.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = current.album
        }
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let artwork = artwork(for: current.artworkPath) {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        centre.nowPlayingInfo = info
        centre.playbackState = isPlaying ? .playing : .paused
    }

    // MARK: - playing

    /// Play a single track, replacing the queue.
    public func play(_ track: MusicTrack) {
        begin(track, queue: [track], index: 0)
    }

    /// Play a list, starting at `start`.
    public func play(_ tracks: [MusicTrack], startAt start: Int = 0) {
        guard !tracks.isEmpty else { return }
        begin(tracks[min(max(start, 0), tracks.count - 1)], queue: tracks, index: start)
    }

    private func begin(_ track: MusicTrack, queue tracks: [MusicTrack], index start: Int) {
        queue = tracks
        index = min(max(start, 0), max(tracks.count - 1, 0))
        reorder()
        history.removeAll()
        consecutiveFailures = 0
        beginPlayback(track)
    }

    /// Append to the end of the current queue (used by the library's "play all"
    /// and by downloads finishing).
    public func enqueue(_ track: MusicTrack) {
        queue.append(track)
        // A late arrival goes after everything already lined up, in either order.
        order.append(queue.count - 1)
        if current == nil { beginPlayback(track) } else { saveSession() }
    }

    private func beginPlayback(_ track: MusicTrack) {
        ticker?.cancel()
        ticker = nil
        do {
            let file = try AVAudioFile(forReading: track.url)
            try startEngine(with: file)
            // `play()` raises — not throws — when the engine isn't running or the
            // node has come unattached, so it is only called once both are true.
            guard engine.isRunning, node.engine === engine else { throw PlayerError.engineStopped }
            self.file = file
            node.volume = Float(min(max(volume, 0), 1))
            schedule(from: 0)
            if !loadPaused { node.play() }
            let rate = file.processingFormat.sampleRate
            duration = rate > 0 && file.length > 0 ? Double(file.length) / rate : track.duration
        } catch {
            // An unplayable file (a codec AVFoundation does not handle, or an
            // audio device that has gone away) should not wedge the queue. Skip
            // to the next one — but give up after a full lap, rather than
            // recursing round a queue where nothing plays.
            consecutiveFailures += 1
            if consecutiveFailures >= max(queue.count, 1) {
                consecutiveFailures = 0
                stop()
                return
            }
            current = nil
            isPlaying = false
            spectrum.isEnabled = false
            writeSidecar()
            advance(step: 1, skippingUnplayable: true)
            return
        }
        consecutiveFailures = 0
        if let previous = current, previous != track { history.append(previous) }
        current = track
        position = 0
        chapters = []
        chapterIndex = nil
        MusicChapters.shared.load(track.path) { [weak self] list in
            guard let self, self.current == track else { return }
            self.chapters = list
            self.followChapter()
        }
        if loadPaused {
            // Restored from the last run, paused: cued up, silent.
            isPlaying = false
        } else {
            isPlaying = true
            spectrum.isEnabled = wantsSpectrum
            startTicker()
        }
        writeSidecar()
        saveSession()
    }

    /// Set while restoring a paused session: load the track without playing it.
    private var loadPaused = false

    enum PlayerError: Error {
        /// The engine refused to start (usually a device that has gone away).
        case engineStopped
    }

    /// Stop the node and queue `file` from `frame` onwards.
    ///
    /// `node.stop()` fires the previous segment's completion handler, so the
    /// token check in the handler is what keeps that from advancing the queue.
    private func schedule(from frame: AVAudioFramePosition) {
        guard let file else { return }
        scheduleToken += 1
        let token = scheduleToken
        node.stop()
        seekFrame = frame
        let remaining = AVAudioFrameCount(max(0, file.length - frame))
        guard remaining > 0 else { return }
        node.scheduleSegment(
            file,
            startingFrame: frame,
            frameCount: remaining,
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.scheduleToken == token else { return }
                // Repeat-one re-schedules the same track rather than advancing;
                // `beginPlayback` skips the history entry for the same track.
                if self.repeatMode == .one, let track = self.current {
                    self.beginPlayback(track)
                } else {
                    self.advance(step: 1, auto: true)
                }
            }
        }
    }

    public func toggle() {
        isPlaying ? pause() : resume()
    }

    public func resume() {
        guard file != nil else {
            // Nothing loaded: start the library.
            if let tracks = libraryProvider?(), !tracks.isEmpty { play(tracks) }
            return
        }
        node.play()
        isPlaying = true
        spectrum.isEnabled = wantsSpectrum
        startTicker()
        writeSidecar()
    }

    public func pause() {
        node.pause()
        isPlaying = false
        ticker?.cancel()
        ticker = nil
        // Leave the analyser running for a moment: the engine is still pouring
        // silence into the tap, so the visualiser's bars drain instead of
        // freezing mid-air behind the fade.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, !self.isPlaying else { return }
            self.spectrum.isEnabled = false
        }
        writeSidecar()
    }

    /// The next song: inside a full album, its next song; after its last, the
    /// next track.
    public func next() {
        if let chapterIndex, chapters.indices.contains(chapterIndex + 1) {
            seek(toSeconds: chapters[chapterIndex + 1].start + 0.05)
            return
        }
        advance(step: 1)
    }

    public func previous() {
        // Inside an album: back to the start of this song, then the one before.
        if let chapterIndex, let song = chapter {
            if position - song.start > 3 {
                seek(toSeconds: song.start + 0.05)
                return
            }
            if chapterIndex > 0 {
                seek(toSeconds: chapters[chapterIndex - 1].start + 0.05)
                return
            }
        }
        // Typical player behaviour: restart the track first, step back on a
        // second press.
        if position > 3 {
            seek(toFraction: 0)
            return
        }
        if let last = history.popLast() {
            if let existing = queue.firstIndex(of: last) { index = existing }
            beginPlayback(last)
            return
        }
        advance(step: -1)
    }

    public func seek(toSeconds seconds: Double) {
        guard duration > 0 else { return }
        seek(toFraction: seconds / duration)
    }

    public func seek(toFraction fraction: Double) {
        guard let file else { return }
        let clamped = min(max(fraction, 0), 1)
        let frame = AVAudioFramePosition((Double(file.length) * clamped).rounded())
        let wasPlaying = isPlaying
        schedule(from: frame)
        if wasPlaying { node.play() }
        position = Double(frame) / file.processingFormat.sampleRate
        followChapter(publish: false)
        writeSidecar()
    }

    /// Keep `chapterIndex` on the song at the playhead; a new song is news for
    /// the bar and the system's now-playing.
    private func followChapter(publish: Bool = true) {
        let now = MusicChapter.index(in: chapters, at: position)
        guard now != chapterIndex else { return }
        chapterIndex = now
        if publish { writeSidecar() }
    }

    /// Play song `index` of the album.
    public func jump(toChapter index: Int) {
        guard chapters.indices.contains(index) else { return }
        seek(toSeconds: chapters[index].start + 0.05)
        if !isPlaying { resume() }
    }

    /// The next track, skipping the rest of an album's songs.
    public func nextTrack() {
        advance(step: 1)
    }

    public func remove(_ track: MusicTrack) {
        guard let at = queue.firstIndex(of: track) else { return }
        queue.remove(at: at)
        // Drop it from the walk and close the gap it leaves in the indices.
        order = order.filter { $0 != at }.map { $0 > at ? $0 - 1 : $0 }
        if track == current {
            if queue.isEmpty {
                stop()
            } else {
                index = min(at, queue.count - 1)
                beginPlayback(queue[index])
            }
        } else if at < index {
            index -= 1
        }
    }

    public func stop() {
        scheduleToken += 1
        consecutiveFailures = 0
        node.stop()
        file = nil
        ticker?.cancel()
        ticker = nil
        current = nil
        chapters = []
        chapterIndex = nil
        isPlaying = false
        position = 0
        duration = 0
        spectrum.isEnabled = false
        writeSidecar()
        saveSession()
    }

    /// Step through the queue.
    ///
    /// `auto` is a track that ended by itself: with repeat off that stops at the
    /// end of the queue instead of wrapping. Manual next/previous always wrap —
    /// pressing next on the last track should go somewhere.
    private func advance(step: Int, skippingUnplayable: Bool = false, auto: Bool = false) {
        guard !queue.isEmpty else {
            stop()
            return
        }
        if order.count != queue.count { reorder() }
        let next = (order.firstIndex(of: index) ?? 0) + step
        if next >= order.count {
            if auto && repeatMode == .off {
                stop()
                return
            }
            index = order[0]
        } else if next < 0 {
            index = order[order.count - 1]
        } else {
            index = order[next]
        }
        beginPlayback(queue[index])
    }

    // MARK: - position

    private func startTicker() {
        guard ticker == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: 0.5)
        timer.setEventHandler { [weak self] in
            guard let self, let file = self.file else { return }
            self.position = self.currentPosition(of: file)
            self.followChapter()
            // The system's now-playing clock runs itself from the rate given
            // when playback changed; only the bar's sidecar needs the tick.
            self.writeSidecar(publish: false)
        }
        timer.resume()
        ticker = timer
    }

    /// Where playback is now: the frame the segment started at, plus how far the
    /// node has rendered into it.
    private func currentPosition(of file: AVAudioFile) -> Double {
        let rate = file.processingFormat.sampleRate
        guard let nodeTime = node.lastRenderTime, let playerTime = node.playerTime(forNodeTime: nodeTime) else {
            return Double(seekFrame) / rate
        }
        let frame = min(seekFrame + playerTime.sampleTime, file.length)
        return Double(frame) / rate
    }

    // MARK: - surviving a restart

    /// The queue and where in it, rewritten when the track changes. Position
    /// and play state come from the sidecar, which is already rewritten twice
    /// a second while playing.
    private struct Session: Codable {
        var queue: [MusicTrack]
        var index: Int
        var current: String
    }

    private var sessionURL: URL {
        KShellPaths.cacheDirectory.appendingPathComponent("music-session.json")
    }

    private func saveSession() {
        guard let current else {
            try? FileManager.default.removeItem(at: sessionURL)
            return
        }
        let session = Session(queue: queue, index: index, current: current.path)
        guard let data = try? JSONEncoder().encode(session) else { return }
        try? FileManager.default.createDirectory(at: KShellPaths.cacheDirectory, withIntermediateDirectories: true)
        try? data.write(to: sessionURL, options: .atomic)
    }

    /// Pick up where the last run left off. Restarting the shell (an update, a
    /// crash, `launchctl kickstart`) used to cut the music dead and lose the
    /// place; now music that was playing in the last `playingFor` carries on
    /// from the same moment, and anything else from the last `keepFor` comes
    /// back cued up and paused, so play continues it. Stopped stays stopped.
    public func restoreSession(playingFor: TimeInterval = 15 * 60, keepFor: TimeInterval = 12 * 3600) {
        guard current == nil,
              let data = try? Data(contentsOf: sessionURL),
              let session = try? JSONDecoder().decode(Session.self, from: data),
              !session.queue.isEmpty else { return }
        let sidecarURL = KShellPaths.cacheDirectory.appendingPathComponent("now-playing.json")
        guard let sidecar = try? Data(contentsOf: sidecarURL),
              let state = try? JSONSerialization.jsonObject(with: sidecar) as? [String: Any],
              let was = state["state"] as? String, was != "stopped",
              let modified = (try? FileManager.default.attributesOfItem(atPath: sidecarURL.path))?[.modificationDate] as? Date else { return }
        let age = Date().timeIntervalSince(modified)
        guard age < keepFor else { return }
        let start = session.queue.firstIndex { $0.path == session.current } ?? session.index
        guard session.queue.indices.contains(start),
              FileManager.default.fileExists(atPath: session.queue[start].path) else { return }
        let position = state["position"] as? Double ?? 0
        loadPaused = !(was == "playing" && age < playingFor)
        play(session.queue, startAt: start)
        loadPaused = false
        if position > 1, current?.path == session.current { seek(toSeconds: position) }
    }

    // MARK: - sidecar

    /// Mirrors the state to `now-playing.json` for the bar's script widgets.
    /// The sidecar as last written, less the position, and when.
    private var lastSidecar: [String: Any]?
    private var lastSidecarWrite = Date.distantPast

    private func writeSidecar(publish: Bool = true) {
        let payload: [String: Any] = [
            "source": "kshell",
            "title": playingTitle ?? "",
            "artist": current?.displayArtist ?? "",
            "album": chapter == nil ? (current?.album ?? "") : (current?.displayTitle ?? ""),
            "state": isPlaying ? "playing" : (current == nil ? "stopped" : "paused"),
            "position": position,
            "duration": duration,
            "artwork": current?.artworkPath ?? "",
        ]
        // The ticker calls this twice a second, mostly with only the position
        // moved: a write that often is wasted on scripts that want the title.
        // The position is kept within two seconds; anything else goes at once.
        if !publish {
            var settled = payload
            settled["position"] = nil
            let sameRest = (settled as NSDictionary).isEqual(to: lastSidecar ?? [:])
            if sameRest, Date().timeIntervalSince(lastSidecarWrite) < 2 { return }
            lastSidecar = settled
        } else {
            var settled = payload
            settled["position"] = nil
            lastSidecar = settled
        }
        lastSidecarWrite = Date()
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        let url = KShellPaths.cacheDirectory.appendingPathComponent("now-playing.json")
        try? FileManager.default.createDirectory(
            at: KShellPaths.cacheDirectory,
            withIntermediateDirectories: true
        )
        try? data.write(to: url)
        if publish { publishNowPlaying() }
    }
}
