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
