import AppKit
import Combine
import SwiftUI

// MARK: - what the now-playing widget shows

/// What the bar's now-playing widget shows: the song, the line of it being
/// sung, or nothing. alt-p (`kshell trigger now_playing_cycle`) steps through
/// them in that order; the choice outlives a restart.
public enum NowPlayingMode: String, CaseIterable, Sendable {
    case song, lyrics, hidden

    public var next: NowPlayingMode {
        switch self {
        case .song: .lyrics
        case .lyrics: .hidden
        case .hidden: .song
        }
    }
}

public final class NowPlayingWidget: ObservableObject {
    public static let shared = NowPlayingWidget()

    /// The widget the mode applies to, by its `name`.
    public static let name = "now_playing"
    private static let key = "now_playing_mode"

    @Published public private(set) var mode: NowPlayingMode

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = defaults.string(forKey: Self.key).flatMap(NowPlayingMode.init(rawValue:)) ?? .song
    }

    /// On to the next mode; returns it.
    @discardableResult
    public func cycle() -> NowPlayingMode {
        set(mode.next)
        return mode
    }

    public func set(_ new: NowPlayingMode) {
        mode = new
        defaults.set(new.rawValue, forKey: Self.key)
    }
}

// MARK: - the line being sung

/// The line of the playing song being sung now, for the bar: worked out ten
/// times a second while the widget shows lyrics and the song has synced ones,
/// and published only when it changes — so the bar redraws once a line.
final class BarLyrics: ObservableObject {
    static let shared = BarLyrics()

    /// A line, and when it's sung.
    struct Current: Equatable {
        /// Which line it is, so a repeated chorus still rolls in anew.
        let index: Int
        /// The words ("" in an instrumental gap).
        let text: String
        /// When it starts, and when the next one does (seconds into the song).
        let start: Double
        let end: Double
        /// Where the song starts in its file.
        let offset: Double

        /// How far through its words the singing is, 0…1. Lyrics only say
        /// when a line starts, so it's paced at a singing speed — about
        /// thirteen letters a second — and never past the next line.
        func progress(at position: Double) -> Double {
            let now = position - offset
            let singing = min(max(end - start, 0.3), max(1.0, Double(text.count) / 13))
            return min(1, max(0, (now - start) / singing))
        }
    }

    /// The line being sung; nil before the first, or without synced lyrics.
    @Published private(set) var current: Current?

    private var timer: Timer?
    private var watches: Set<AnyCancellable> = []

    private init() {
        NowPlayingWidget.shared.$mode
            .combineLatest(MusicLyrics.shared.$lyrics)
            .receive(on: RunLoop.main)
            .sink { [weak self] mode, lyrics in self?.follow(mode == .lyrics ? lyrics : nil) }
            .store(in: &watches)
    }

    private func follow(_ lyrics: Lyrics?) {
        timer?.invalidate()
        timer = nil
        guard let lyrics, lyrics.synced else {
            current = nil
            return
        }
        let tick = { [weak self] in
            guard let self else { return }
            let player = MusicPlayer.shared
            let now = lyrics.line(at: player.livePosition() - lyrics.offset)
            guard now != self.current?.index else { return }
            self.current = now.map { at in
                let line = lyrics.lines[at]
                let next = lyrics.lines.dropFirst(at + 1).first { $0.time != nil }?.time
                let start = line.time ?? 0
                return Current(index: at, text: line.text, start: start,
                               end: next ?? start + 6, offset: lyrics.offset)
            }
        }
        tick()
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in tick() }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

// MARK: - in the bar

/// The now-playing widget's label: the song, or — in lyrics mode, while the
/// song has synced lyrics — the line being sung, in a window of fixed width
/// (so the bar doesn't jump about from line to line) that a long line scrolls
/// through, each new line rolling up into it.
struct NowPlayingLabel: View {
    /// The song, as the widget's script has it.
    let song: String
    let font: Font
    let colour: Color
    /// How wide the window onto a line is.
    let width: CGFloat
    @ObservedObject private var widget = NowPlayingWidget.shared
    @ObservedObject private var lyrics = BarLyrics.shared

    var body: some View {
        if widget.mode == .lyrics, let current = lyrics.current {
            ZStack(alignment: .leading) {
                LyricTicker(current: current, font: font, colour: colour, width: width)
                    .id(current.index)
                    .transition(.asymmetric(
                        insertion: .offset(y: 14).combined(with: .opacity),
                        removal: .offset(y: -14).combined(with: .opacity)
                    ))
            }
            .frame(width: width, alignment: .leading)
            .clipped()
            .animation(.spring(response: 0.38, dampingFraction: 0.86), value: current.index)
        } else {
            Text(song)
                .font(font)
                .foregroundColor(colour)
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.9)
        }
    }
}

/// One line in a window `width` wide, following the singing: the words
/// sung so far fill in at full colour, those to come wait dimmer, and a line
/// too long for the window scrolls along with the words, keeping the one
/// being sung in view — its cut ends fading.
struct LyricTicker: View {
    let current: BarLyrics.Current
    let font: Font
    let colour: Color
    let width: CGFloat
    @ObservedObject private var player = MusicPlayer.shared
    @State private var length: CGFloat = 0

    /// Where in the window the words being sung are kept, once the line has
    /// to scroll to keep them in view.
    static let readingPoint: CGFloat = 0.45

    var body: some View {
        // a gap is a note, and nothing to follow
        if current.text.isEmpty {
            Text("♪").font(font).foregroundColor(colour.opacity(0.7))
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !player.isPlaying)) { _ in
                let progress = CGFloat(current.progress(at: player.livePosition()))
                let reach = progress * length
                let overflow = max(0, length - width)
                let shift = -min(overflow, max(0, reach - width * Self.readingPoint))
                ZStack(alignment: .leading) {
                    words.foregroundColor(colour.opacity(0.45))
                    words.foregroundColor(colour)
                        .mask { sung(reach) }
                }
                .fixedSize()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { length = $0 }
                .offset(x: shift)
                .frame(width: width, alignment: .leading)
                .clipped()
                .mask { ends(scrolled: shift < -0.5, more: overflow + shift > 1) }
            }
        }
    }

    private var words: Text {
        Text(current.text).font(font)
    }

    /// The part sung so far, with a soft leading edge.
    private func sung(_ reach: CGFloat) -> some View {
        let soft: CGFloat = 10
        let total = max(length, 1)
        return LinearGradient(stops: [
            .init(color: .black, location: 0),
            .init(color: .black, location: max(0, min(1, (reach - soft) / total))),
            .init(color: .clear, location: max(0.0001, min(1, (reach + soft) / total))),
        ], startPoint: .leading, endPoint: .trailing)
    }

    /// The window's ends fade where they cut the line.
    private func ends(scrolled: Bool, more: Bool) -> some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [scrolled ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 10)
            Color.black
            LinearGradient(colors: [.black, more ? .clear : .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 14)
        }
    }
}
