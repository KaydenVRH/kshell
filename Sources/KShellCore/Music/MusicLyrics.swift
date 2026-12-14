import AVFoundation
import Combine
import CryptoKit
import Foundation

/// One line of a song's words: when it's sung (synced lyrics), and what.
public struct LyricLine: Equatable, Identifiable, Sendable {
    public let id: Int
    /// Seconds into the song; nil for plain lyrics.
    public let time: Double?
    /// The words; empty for an instrumental gap.
    public let text: String
}

/// The words of the song that's playing.
public struct Lyrics: Equatable, Sendable {
    public let lines: [LyricLine]
    /// The lines carry times, so the one being sung can be followed.
    public let synced: Bool
    /// Where the song starts in its file (an album's chapter), plus how far
    /// its lyrics were moved to meet the singing in it (`LyricsAlignment`),
    /// so a line's time maps onto the player's.
    public let offset: Double
    /// Where they came from: `lrclib` or `file`.
    public let source: String

    /// How fast the song is sung, in letters a second: synced lyrics only
    /// time each line, so this is read off them — the busier lines (the
    /// upper quartile of letters over the time to the next line; quieter
    /// ones have a pause in them) — and kept between 6 and 24. A ballad and
    /// a rap verse differ by three times, which a single pace for every song
    /// got wrong both ways: racing ahead of one, trailing the other.
    public var pace: Double {
        var rates: [Double] = []
        var previous: LyricLine?
        for line in lines where line.time != nil {
            if let previous, let start = previous.time, let end = line.time, !previous.text.isEmpty {
                let gap = end - start
                if gap > 0.5 && gap < 6 { rates.append(Double(previous.text.count) / gap) }
            }
            previous = line
        }
        guard rates.count >= 4 else { return 13 }
        let sorted = rates.sorted()
        return min(24, max(6, sorted[Int(Double(sorted.count - 1) * 0.75)]))
    }

    /// The line being sung at `seconds` into the song, if any has begun.
    public func line(at seconds: Double) -> Int? {
        guard synced else { return nil }
        // a touch early: the eye reads ahead of the voice
        let now = seconds + 0.2
        var found: Int?
        for line in lines {
            guard let time = line.time else { continue }
            if time <= now { found = line.id } else { break }
        }
        return found
    }
}

/// The lyrics of whatever kshell's player is playing — for the songs that
/// have them. They come from the file itself when it carries them, and
/// otherwise from LRCLIB (lrclib.net), an open lyrics database: only the
/// song's title, artist, album and length are sent. Synced lyrics are
/// preferred, so the line being sung can be followed. What's found — and
/// what isn't — is kept on disk, so each song is asked about once.
public final class MusicLyrics: ObservableObject {
    public static let shared = MusicLyrics()

    /// The lyrics of the song playing, when it has any.
    @Published public private(set) var lyrics: Lyrics?
    /// Still looking for the song playing.
    @Published public private(set) var looking = false

    private var watch: AnyCancellable?
    private var key: String?
    private var task: Task<Void, Never>?

    /// What's asked for: a song, as LRCLIB knows songs.
    public struct Song: Equatable, Sendable {
        var title: String
        var artist: String
        var album: String
        var duration: Double
        /// Where it starts in its file.
        var offset: Double
        /// The file, when the song is the whole of it (for its own lyrics).
        var file: URL?
        var key: String

        public init(title: String, artist: String, album: String, duration: Double, offset: Double,
                    file: URL?, key: String) {
            self.title = title
            self.artist = artist
            self.album = album
            self.duration = duration
            self.offset = offset
            self.file = file
            self.key = key
        }
    }

    public func start() {
        guard watch == nil else { return }
        let player = MusicPlayer.shared
        watch = player.$current.combineLatest(player.$chapterIndex)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in
                // the chapter and the title settle together a beat later
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self?.follow() }
            }
    }

    public func stop() {
        watch = nil
        task?.cancel()
    }

    /// The song now playing, as something to look up.
    static func song(playing player: MusicPlayer) -> Song? {
        guard let track = player.current else { return nil }
        if let chapter = player.chapter {
            // an album's song: chapters are usually "Artist - Title"
            let (artist, title) = split(chapter.title, fallbackArtist: track.artist)
            return Song(title: title, artist: artist, album: "", duration: chapter.length,
                        offset: chapter.start, file: nil, key: track.path + "#" + chapter.title)
        }
        // a whole album in one file, without its songs marked, has no words to find
        guard track.duration < 15 * 60 || track.duration <= 0 else { return nil }
        let (artist, title) = split(track.displayTitle, fallbackArtist: track.artist)
        return Song(title: title, artist: artist, album: track.album, duration: track.duration,
                    offset: 0, file: track.url, key: track.path)
    }

    /// "Artist - Title" into its two halves; a title without one keeps the
    /// artist it came with.
    public static func split(_ text: String, fallbackArtist: String) -> (artist: String, title: String) {
        for separator in [" - ", " – ", " — "] {
            if let range = text.range(of: separator) {
                let artist = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                let title = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if !artist.isEmpty, !title.isEmpty { return (artist, clean(title)) }
            }
        }
        return (fallbackArtist, clean(text))
    }

    /// A title without the video's dressing: "(Official Video)", "[Lyrics]",
    /// a YouTube id, "Topic".
    static func clean(_ title: String) -> String {
        var text = title
        let noise = ["official", "video", "audio", "lyric", "visuali", "music video", "hd", "4k", "mv", "remaster", "full album"]
        let pattern = #"\s*[\(\[【][^\)\]】]*[\)\]】]"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed()
            for match in matches {
                guard let range = Range(match.range, in: text) else { continue }
                let inside = text[range].lowercased()
                // a YouTube id ([abcDEF12345]) or the video's dressing goes;
                // "(feat. …)" or "(Remix)" is part of the title and stays
                let bare = inside.trimmingCharacters(in: CharacterSet(charactersIn: " []"))
                let isID = bare.count == 11 && !bare.contains(" ")
                if isID || noise.contains(where: { inside.contains($0) }) { text.removeSubrange(range) }
            }
        }
        return text.replacingOccurrences(of: " - Topic", with: "").trimmingCharacters(in: .whitespaces)
    }

    private func follow() {
        let player = MusicPlayer.shared
        let song = Self.song(playing: player)
        guard song?.key != key else { return }
        key = song?.key
        task?.cancel()
        lyrics = nil
        guard let song else { looking = false; return }
        looking = true
        task = Task.detached(priority: .utility) {
            let found = await MusicLyrics.find(song)
            await MainActor.run {
                let store = MusicLyrics.shared
                guard store.key == song.key else { return }
                store.looking = false
                store.lyrics = found
            }
        }
    }

    // MARK: finding them

    private struct Cached: Codable {
        var synced: String?
        var plain: String?
        var source: String
        var checked: Date
        /// How far the synced lyrics were moved to meet the singing in this
        /// file; nil until it has been listened to.
        var shift: Double?
    }

    static var folder: URL {
        let url = KShellPaths.cacheDirectory.appendingPathComponent("lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func cacheFile(_ song: Song) -> URL {
        let name = SHA256.hash(data: Data(song.key.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".json")
    }

    public static func find(_ song: Song) async -> Lyrics? {
        let file = cacheFile(song)
        if let data = try? Data(contentsOf: file), let cached = try? JSONDecoder().decode(Cached.self, from: data) {
            let fresh = Date().timeIntervalSince(cached.checked) < 3 * 24 * 3600
            if cached.synced != nil || cached.plain != nil || fresh {
                return aligned(cached, song, cache: file)
            }
        }
        var found = Cached(synced: nil, plain: nil, source: "none", checked: Date())
        if let url = song.file, let own = await embedded(in: url) {
            found = Cached(synced: own.contains("[0") ? own : nil, plain: own.contains("[0") ? nil : own,
                           source: "file", checked: Date())
        } else {
            switch await lrclib(song) {
            case .found(let remote): found = remote
            case .none: break
            // offline, or LRCLIB down: ask again next time rather than
            // remembering there's nothing
            case .failed: return nil
            }
            if Task.isCancelled { return nil }
        }
        if let data = try? JSONEncoder().encode(found) { try? data.write(to: file) }
        return aligned(found, song, cache: file)
    }

    /// The lyrics found, moved to meet the singing when they were timed to
    /// another cut of the song (a music video's longer intro): LRCLIB's synced
    /// lyrics for a song that is the whole of its file are listened against it
    /// once, and the move kept with them.
    private static func aligned(_ found: Cached, _ song: Song, cache: URL) -> Lyrics? {
        var found = found
        guard let plain = lyrics(synced: found.synced, plain: found.plain, offset: song.offset, source: found.source) else {
            return nil
        }
        if found.shift == nil, plain.synced, found.source == "lrclib", let url = song.file {
            let shift = LyricsAlignment.shift(for: plain, in: url)
            // skipped on to another song mid-listen: don't keep half an answer
            if Task.isCancelled { return plain }
            found.shift = shift
            if let data = try? JSONEncoder().encode(found) { try? data.write(to: cache) }
        }
        guard let shift = found.shift, shift != 0 else { return plain }
        return Lyrics(lines: plain.lines, synced: plain.synced, offset: song.offset + shift, source: plain.source)
    }

    /// Words the file carries itself (an iTunes or ID3 lyrics tag).
    private static func embedded(in url: URL) async -> String? {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.metadata) else { return nil }
        let wanted: [AVMetadataIdentifier] = [.iTunesMetadataLyrics, .id3MetadataUnsynchronizedLyric]
        for item in items where item.identifier.map(wanted.contains) == true {
            if let text = try? await item.load(.stringValue), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
            }
        }
        return nil
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": "kshell"]
        config.timeoutIntervalForRequest = 10
        return URLSession(configuration: config)
    }()

    private struct Record: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private enum Answer {
        case found(Cached), none, failed
    }

    /// Ask LRCLIB: the exact song first, then a looser search, keeping only a
    /// result that is this song — same title and artist, about as long.
    private static func lrclib(_ song: Song) async -> Answer {
        var answered = false
        func url(_ path: String, _ items: [(String, String)]) -> URL? {
            var parts = URLComponents(string: "https://lrclib.net/api/" + path)
            parts?.queryItems = items.filter { !$0.1.isEmpty }.map { URLQueryItem(name: $0.0, value: $0.1) }
            return parts?.url
        }
        var candidates: [Record] = []
        if song.duration > 0, let exact = url("get", [("track_name", song.title), ("artist_name", song.artist),
                                                      ("album_name", song.album), ("duration", String(Int(song.duration.rounded())))]),
           let (data, response) = try? await session.data(from: exact) {
            answered = true
            if (response as? HTTPURLResponse)?.statusCode == 200,
               let record = try? JSONDecoder().decode(Record.self, from: data) {
                candidates.append(record)
            }
        }
        if candidates.isEmpty {
            for query in [[("track_name", song.title), ("artist_name", song.artist)], [("q", "\(song.artist) \(song.title)")]] {
                guard !Task.isCancelled, let search = url("search", query),
                      let (data, _) = try? await session.data(from: search) else { continue }
                answered = true
                guard let records = try? JSONDecoder().decode([Record].self, from: data) else { continue }
                candidates += records.filter { matches($0, song) }
                if !candidates.isEmpty { break }
            }
        }
        // synced over plain, and the nearest length
        let best = candidates
            .filter { $0.instrumental != true && ($0.syncedLyrics?.isEmpty == false || $0.plainLyrics?.isEmpty == false) }
            .sorted { a, b in
                let aSynced = a.syncedLyrics?.isEmpty == false, bSynced = b.syncedLyrics?.isEmpty == false
                if aSynced != bSynced { return aSynced }
                return abs((a.duration ?? 0) - song.duration) < abs((b.duration ?? 0) - song.duration)
            }
            .first
        guard let best else { return answered ? .none : .failed }
        return .found(Cached(synced: best.syncedLyrics?.isEmpty == false ? best.syncedLyrics : nil,
                             plain: best.plainLyrics, source: "lrclib", checked: Date()))
    }

    /// Whether a search result is this song and not just one like it.
    private static func matches(_ record: Record, _ song: Song) -> Bool {
        let title = normal(song.title), artist = normal(song.artist)
        let theirs = normal(record.trackName ?? ""), theirArtist = normal(record.artistName ?? "")
        // LRCLIB's titles sometimes carry the artist ("Artist - Title")
        let titleMatches = theirs == title || theirs.hasSuffix(" " + title) || theirs == artist + " " + title
        let artistMatches = artist.isEmpty || theirArtist.contains(artist) || artist.contains(theirArtist) || theirs.contains(artist)
        let lengthMatches = song.duration <= 0 || record.duration.map { abs($0 - song.duration) <= 4 } ?? true
        return titleMatches && artistMatches && lengthMatches
    }

    /// Lowercased words only, for comparing titles.
    static func normal(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let words = folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return words.joined(separator: " ")
    }

    // MARK: reading them

    static func lyrics(synced: String?, plain: String?, offset: Double, source: String) -> Lyrics? {
        if let synced, let lines = parse(lrc: synced), !lines.isEmpty {
            return Lyrics(lines: lines, synced: true, offset: offset, source: source)
        }
        guard let plain else { return nil }
        let lines = plain.components(separatedBy: .newlines).enumerated().map { LyricLine(id: $0, time: nil, text: $1.trimmingCharacters(in: .whitespaces)) }
        guard lines.contains(where: { !$0.text.isEmpty }) else { return nil }
        return Lyrics(lines: lines, synced: false, offset: offset, source: source)
    }

    /// LRC: `[mm:ss.xx]words`, any number of stamps a line, `[offset:±ms]`.
    static func parse(lrc: String) -> [LyricLine]? {
        guard let stamp = try? NSRegularExpression(pattern: #"\[(\d+):(\d+(?:[.:]\d+)?)\]"#) else { return nil }
        var shift = 0.0
        var timed: [(Double, String)] = []
        for raw in lrc.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("[offset:") {
                let value = line.dropFirst(8).dropLast().trimmingCharacters(in: .whitespaces)
                shift = (Double(value) ?? 0) / 1000
                continue
            }
            let range = NSRange(line.startIndex..., in: line)
            let stamps = stamp.matches(in: line, range: range)
            guard !stamps.isEmpty, let last = stamps.last, let end = Range(last.range, in: line) else { continue }
            let text = String(line[end.upperBound...]).trimmingCharacters(in: .whitespaces)
            for match in stamps {
                guard let m = Range(match.range(at: 1), in: line), let s = Range(match.range(at: 2), in: line) else { continue }
                let minutes = Double(line[m]) ?? 0
                let seconds = Double(line[s].replacingOccurrences(of: ":", with: ".")) ?? 0
                timed.append((max(0, minutes * 60 + seconds - shift), text))
            }
        }
        guard !timed.isEmpty else { return nil }
        return timed.sorted { $0.0 < $1.0 }.enumerated().map { LyricLine(id: $0, time: $1.0, text: $1.1) }
    }
}
