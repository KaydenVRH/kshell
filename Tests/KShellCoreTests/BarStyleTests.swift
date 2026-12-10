import XCTest
@testable import KShellCore

final class BarStyleTests: XCTestCase {
    func testStyleWinsOverTheOlderShape() {
        XCTAssertEqual(BarStyle.parse("pills", shape: "panel"), .pills)
        XCTAssertEqual(BarStyle.parse(nil, shape: "panel"), .plate)
        XCTAssertEqual(BarStyle.parse(nil, shape: "bar"), .strip)
        XCTAssertEqual(BarStyle.parse("Notch", shape: nil), .notch)
        XCTAssertEqual(BarStyle.parse("nonsense", shape: nil), .strip)
    }

    func testConfigReadsStyle() throws {
        let config = try ShellConfig.parse(toml: """
        [bar]
        shape = "panel"
        style = "dock"
        """)
        XCTAssertEqual(config.bar.style, .dock)
        XCTAssertFalse(config.bar.panelShape)
    }

    func testEachStyleCutsTheBar() {
        var bar = BarConfig()
        bar.height = 34
        XCTAssertTrue(BarStyle.plate.shape(bar).panelShape)
        XCTAssertFalse(BarStyle.strip.shape(bar).panelShape)

        let dock = BarStyle.dock.shape(bar)
        XCTAssertEqual(dock.edge, .bottom)
        XCTAssertEqual(dock.height, 42)

        let float = BarStyle.float.shape(bar)
        XCTAssertEqual(float.marginY, 6)
        XCTAssertEqual(float.cornerRadius, 14)

        // the notch's wings reach a little below it
        XCTAssertEqual(BarStyle.notch.shape(bar).height, 38)
        // a bottom bar asked for pills still goes to the top, beside the notch
        bar.edge = .bottom
        XCTAssertEqual(BarStyle.pills.shape(bar).edge, .top)
    }

    func testOnlyTheFloatingStylesClearTheNotch() {
        XCTAssertEqual(Set(BarStyle.allCases.filter(\.clearsNotch)), [.float, .split, .pills, .dock])
    }

    /// The gaps for a 34-point bar across the top are what the user's
    /// AeroSpace config already had: 15 on the built-in display, 45 elsewhere.
    func testWindowGapsKeepClearOfTheBar() {
        var bar = BarConfig()
        bar.height = 34
        let strip = BarStyles.gaps(for: BarStyle.strip.shape(bar), notch: 32)
        XCTAssertEqual(strip.builtIn, 15)
        XCTAssertEqual(strip.other, 45)
        XCTAssertEqual(strip.bottom, 10)

        // float hangs below the notch on the built-in display only
        let float = BarStyles.gaps(for: BarStyle.float.shape(bar), notch: 32)
        XCTAssertEqual(float.builtIn, 6 + 34 + 13)
        XCTAssertEqual(float.other, 6 + 34 + 11)

        let dock = BarStyles.gaps(for: BarStyle.dock.shape(bar), notch: 32)
        XCTAssertEqual(dock.builtIn, 10)
        XCTAssertEqual(dock.other, 10)
        XCTAssertEqual(dock.bottom, 8 + 42 + 11)
    }

    func testSavingAddsThenReplacesTheStyle() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("kshell-style-\(UUID()).toml")
        defer { try? FileManager.default.removeItem(at: file) }
        try """
        [bar]
        height          = 34
        shape           = "panel"      # bar | panel

        [theme]
        style = "not the bar's"
        """.write(to: file, atomically: true, encoding: .utf8)

        XCTAssertTrue(BarStyles.save(.pills, to: file))
        var text = try String(contentsOf: file, encoding: .utf8)
        let lines = text.components(separatedBy: "\n")
        XCTAssertTrue(lines[3].hasPrefix("style           = \"pills\""), lines[3])
        XCTAssertTrue(text.contains("style = \"not the bar's\""))

        XCTAssertTrue(BarStyles.save(.notch, to: file))
        text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(text.components(separatedBy: "style ").count - 1, 2, "the line is replaced, not added again")
        XCTAssertTrue(text.contains("style           = \"notch\""))
        XCTAssertTrue(text.contains("# strip | plate"), "its comment stays")
        XCTAssertEqual(try ShellConfig.parse(toml: text).bar.style, .notch)
    }
}
