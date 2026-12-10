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

    /// The line being sung ("" in an instrumental gap); nil before the first,
    /// or without synced lyrics.
    @Published private(set) var line: String?
    /// Which line it is, so a repeated chorus still rolls in anew.
    @Published private(set) var index: Int?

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
            index = nil
            line = nil
            return
        }
        let tick = { [weak self] in
            guard let self else { return }
            let player = MusicPlayer.shared
            let now = lyrics.line(at: player.livePosition() - lyrics.offset)
            guard now != self.index else { return }
            self.index = now
            self.line = now.map { lyrics.lines[$0].text }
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
        if widget.mode == .lyrics, let index = lyrics.index, let line = lyrics.line {
            ZStack(alignment: .leading) {
                LyricTicker(text: line.isEmpty ? "♪" : line, font: font, colour: colour, width: width)
                    .id(index)
                    .transition(.asymmetric(
                        insertion: .offset(y: 14).combined(with: .opacity),
                        removal: .offset(y: -14).combined(with: .opacity)
                    ))
            }
            .frame(width: width, alignment: .leading)
            .clipped()
            .animation(.spring(response: 0.38, dampingFraction: 0.86), value: index)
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

/// One line in a window `width` wide: as it is when it fits, and otherwise
/// held a moment, scrolled through to its end, and held there, its ends fading
/// where the window cuts them.
struct LyricTicker: View {
    let text: String
    let font: Font
    let colour: Color
    let width: CGFloat
    @State private var length: CGFloat = 0
    @State private var shift: CGFloat = 0

    /// Points a second: slow enough to read as it goes.
    static let speed: CGFloat = 38

    private var overflow: CGFloat { max(0, length - width) }

    var body: some View {
        Text(text)
            .font(font)
            .foregroundColor(colour)
            .lineLimit(1)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { measured in
                guard abs(measured - length) > 0.5 else { return }
                length = measured
                scroll()
            }
            .offset(x: shift)
            .frame(width: width, alignment: .leading)
            .clipped()
            .mask {
                // the cut ends fade, the start only once it has scrolled off
                HStack(spacing: 0) {
                    LinearGradient(colors: [shift < 0 ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 10)
                    Color.black
                    LinearGradient(colors: [.black, overflow + shift > 1 ? .clear : .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 14)
                }
            }
    }

    private func scroll() {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { shift = 0 }
        guard overflow > 1 else { return }
        withAnimation(.linear(duration: Double(overflow / Self.speed)).delay(0.9)) {
            shift = -overflow
        }
    }
}
