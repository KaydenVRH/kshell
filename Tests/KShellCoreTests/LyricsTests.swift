import XCTest
@testable import KShellCore

final class LyricsTests: XCTestCase {
    func testReadsSyncedLyrics() throws {
        let lines = try XCTUnwrap(MusicLyrics.parse(lrc: """
        [ar:Someone]
        [offset:+500]
        [00:12.50]First line
        [00:20.00][01:05.25]A chorus, sung twice
        [00:30.00]
        """))
        XCTAssertEqual(lines.map(\.text), ["First line", "A chorus, sung twice", "", "A chorus, sung twice"])
        // the offset brings every line half a second earlier
        XCTAssertEqual(lines[0].time ?? 0, 12.0, accuracy: 0.001)
        XCTAssertEqual(lines[3].time ?? 0, 64.75, accuracy: 0.001)
        XCTAssertEqual(lines.map(\.id), [0, 1, 2, 3])
    }

    func testTheLineBeingSung() throws {
        let lyrics = try XCTUnwrap(MusicLyrics.lyrics(synced: "[00:10.00]one\n[00:20.00]two", plain: nil, offset: 0, source: "lrclib"))
        XCTAssertNil(lyrics.line(at: 5))
        XCTAssertEqual(lyrics.line(at: 10), 0)
        XCTAssertEqual(lyrics.line(at: 19.9), 1, "a touch early, as the eye reads ahead")
        XCTAssertEqual(lyrics.line(at: 300), 1)
    }

    func testPlainLyricsHaveNoTimes() throws {
        let lyrics = try XCTUnwrap(MusicLyrics.lyrics(synced: nil, plain: "one\n\ntwo", offset: 0, source: "lrclib"))
        XCTAssertFalse(lyrics.synced)
        XCTAssertNil(lyrics.line(at: 30))
        XCTAssertEqual(lyrics.lines.count, 3)
        XCTAssertNil(MusicLyrics.lyrics(synced: nil, plain: "\n \n", offset: 0, source: "lrclib"), "nothing to show")
    }

    func testAnAlbumsChapterIsArtistAndTitle() {
        let split = MusicLyrics.split("wvrpy - magnolia", fallbackArtist: "Channel")
        XCTAssertEqual(split.artist, "wvrpy")
        XCTAssertEqual(split.title, "magnolia")
        XCTAssertEqual(MusicLyrics.split("Clockwork", fallbackArtist: "Tanger").artist, "Tanger")
    }

    func testTitlesLoseTheirVideoDressing() {
        XCTAssertEqual(MusicLyrics.clean("Get Lucky (Official Video) [5NV6Rdv1a3I]"), "Get Lucky")
        XCTAssertEqual(MusicLyrics.clean("Archive by Night【Full Album】"), "Archive by Night")
        // what's part of the song stays
        XCTAssertEqual(MusicLyrics.clean("Drown (Sewerslvt Remix)"), "Drown (Sewerslvt Remix)")
        XCTAssertEqual(MusicLyrics.normal("Café — Déjà Vu!"), "cafe deja vu")
    }

    // MARK: lining lyrics up with the singing

    /// Lyrics of a song sung in verses: a line every 5 seconds from `first`,
    /// with instrumental breaks between the verses.
    private func song(first: Double) -> Lyrics {
        var lrc = ""
        var time = first
        for verse in 0..<4 {
            for line in 0..<6 {
                lrc += String(format: "[%02d:%05.2f]verse %d, line %d of the song\n", Int(time) / 60, time.truncatingRemainder(dividingBy: 60), verse, line)
                time += 5
            }
            lrc += String(format: "[%02d:%05.2f]\n", Int(time) / 60, time.truncatingRemainder(dividingBy: 60))
            time += 15
        }
        return MusicLyrics.lyrics(synced: lrc, plain: nil, offset: 0, source: "lrclib")!
    }

    /// What the classifier hears in a file where the lyrics of `song(first:)`
    /// are sung from `first`: each line until just before the next, a little
    /// unsure.
    private func singing(first: Double, length: Double) -> [Double] {
        let lyrics = song(first: first)
        var curve = [Double](repeating: 0.05, count: Int(length / LyricsAlignment.step))
        for line in lyrics.lines where !line.text.isEmpty {
            let from = Int((line.time! + 0.3) / LyricsAlignment.step)
            for i in from..<min(curve.count, from + 9) { curve[i] = i % 3 == 0 ? 0.4 : 0.8 }
        }
        return curve
    }

    func testLyricsForAShorterIntroAreMovedToTheSinging() {
        // timed to the single (first line at 12.5s), played from the video,
        // whose intro is 45 seconds longer
        let shift = LyricsAlignment.shift(for: song(first: 12.5), singing: singing(first: 57.5, length: 268))
        XCTAssertEqual(shift, 45, accuracy: 1)
    }

    func testLyricsForALongerIntroAreMovedEarlier() {
        let shift = LyricsAlignment.shift(for: song(first: 30), singing: singing(first: 18, length: 220))
        XCTAssertEqual(shift, -12, accuracy: 1)
    }

    func testLyricsThatFitAreLeftAlone() {
        XCTAssertEqual(LyricsAlignment.shift(for: song(first: 20), singing: singing(first: 20, length: 230)), 0)
        // nothing heard is nothing to go on
        XCTAssertEqual(LyricsAlignment.shift(for: song(first: 20), singing: [Double](repeating: 0, count: 460)), 0)
    }
}
