import XCTest
@testable import KShellCore

final class NowPlayingModeTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "kshell.tests.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// alt-p: the song, the line being sung, nothing, and round again.
    func testCyclesSongLyricsHidden() {
        let widget = NowPlayingWidget(defaults: defaults())
        XCTAssertEqual(widget.mode, .song)
        XCTAssertEqual(widget.cycle(), .lyrics)
        XCTAssertEqual(widget.cycle(), .hidden)
        XCTAssertEqual(widget.cycle(), .song)
    }

    /// Where it was left is where a restart finds it.
    func testTheModeOutlivesARestart() {
        let store = defaults()
        NowPlayingWidget(defaults: store).set(.lyrics)
        XCTAssertEqual(NowPlayingWidget(defaults: store).mode, .lyrics)
    }
}

final class BarLyricsPacingTests: XCTestCase {
    private let alphabet = "abcdefghijklmnopqrstuvwxyz"   // 26 letters: two seconds' singing

    func testALineFillsAtASingingPace() {
        let line = BarLyrics.Current(index: 0, text: alphabet, start: 10, end: 20, offset: 0)
        XCTAssertEqual(line.progress(at: 9), 0)
        XCTAssertEqual(line.progress(at: 11), 0.5, accuracy: 0.001)
        XCTAssertEqual(line.progress(at: 12), 1)
        // then waits, sung, for the next
        XCTAssertEqual(line.progress(at: 18), 1)
    }

    /// A long line in a short gap is sung by the time the next one starts.
    func testNeverRunsPastTheNextLine() {
        let long = String(repeating: alphabet, count: 5)
        let line = BarLyrics.Current(index: 3, text: long, start: 0, end: 3, offset: 0)
        XCTAssertEqual(line.progress(at: 1.5), 0.5, accuracy: 0.001)
        XCTAssertEqual(line.progress(at: 3), 1)
    }

    /// An album's song starts partway into its file.
    func testFollowsAnAlbumsSong() {
        let line = BarLyrics.Current(index: 0, text: alphabet, start: 10, end: 20, offset: 600)
        XCTAssertEqual(line.progress(at: 611), 0.5, accuracy: 0.001)
    }
}

final class LyricWordTests: XCTestCase {
    func testALineIsWordsAndTheSpacesBetween() {
        XCTAssertEqual(LyricTicker.pieces(of: "one two  three").map(String.init), ["one", " ", "two", "  ", "three"])
    }

    /// The word holding the letter being sung; on a space, the word coming.
    func testTheWordBeingSung() {
        let pieces = LyricTicker.pieces(of: "one two three")
        XCTAssertEqual(LyricTicker.word(in: pieces, at: 0), 0)
        XCTAssertEqual(LyricTicker.word(in: pieces, at: 2), 0)
        XCTAssertEqual(LyricTicker.word(in: pieces, at: 3), 2, "the space before 'two' lights 'two'")
        XCTAssertEqual(LyricTicker.word(in: pieces, at: 8), 4)
        XCTAssertNil(LyricTicker.word(in: pieces, at: 13), "past the end: nothing left to sing")
    }
}
