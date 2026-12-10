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
}
