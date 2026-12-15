import AppKit
import XCTest
@testable import KShellCore

final class BarHangTests: XCTestCase {
    private func hang(spans: [ClosedRange<CGFloat>], stretches: Bool = false,
                      side: BarHang.Side = .below) throws -> BarHang {
        let screen = try XCTUnwrap(NSScreen.main ?? NSScreen.screens.first, "needs a display")
        let f = screen.frame
        return BarHang(side: side, line: side == .below ? f.maxY - 34 : f.minY + 50,
                       spans: spans, stretches: stretches, black: stretches,
                       notch: (f.midX - 90)...(f.midX + 90),
                       bar: f.minX...f.maxX, screen: screen, display: "test")
    }

    func testAPanelUnderTheBarsSurfaceMeetsIt() throws {
        let h = try hang(spans: [0...10_000])
        let place = h.place(size: NSSize(width: 400, height: 300), anchor: ["notch"])
        XCTAssertTrue(place.attached)
        XCTAssertEqual(place.rect.maxY, h.line, "flush against the bar's edge")
        XCTAssertEqual(place.rect.midX, h.notch!.middle, accuracy: 1, "under what it unfolds out of")
        XCTAssertEqual(place.attachment, .top)
        // it grows out of a slit along the bar, not a pill in the middle
        XCTAssertEqual(place.seed.height, 2)
        XCTAssertEqual(place.seed.maxY, h.line)
    }

    func testItSlidesAlongToFitUnderTheSurface() throws {
        let f = try hang(spans: []).screen.frame
        // the surface stops short of the middle: it slides along until it's under it
        let h = try hang(spans: [f.minX...(f.midX - 100)])
        let place = h.place(size: NSSize(width: 300, height: 200), anchor: ["notch"])
        XCTAssertTrue(place.attached)
        XCTAssertLessThanOrEqual(place.rect.maxX + h.fillet, f.midX - 100)
    }

    /// A menu sized as a share of the screen can be a fraction of a point
    /// tall; hanging, its top still meets the bar's edge exactly, or the
    /// desktop shows through a sliver along the seam.
    func testAFractionalHeightStillMeetsTheBarExactly() throws {
        let h = try hang(spans: [], stretches: true)
        let place = h.place(size: NSSize(width: 1100.4, height: 729.6), anchor: ["notch"])
        XCTAssertEqual(place.rect.maxY, h.line)
        XCTAssertEqual(place.rect.height, place.rect.height.rounded())
    }

    func testWithNoSurfaceItFloatsJustClear() throws {
        let h = try hang(spans: [])
        let place = h.place(size: NSSize(width: 300, height: 200), anchor: [])
        XCTAssertFalse(place.attached)
        XCTAssertEqual(place.attachment, .none)
        XCTAssertEqual(place.rect.maxY, h.line - BarHang.gap)
    }

    func testTheNotchsWingsReachEverything() throws {
        let h = try hang(spans: [], stretches: true)
        XCTAssertTrue(h.place(size: NSSize(width: 900, height: 400), anchor: ["clock"]).attached)
    }

    func testItStaysOnScreen() throws {
        let h = try hang(spans: [0...10_000])
        let f = h.screen.frame
        let place = h.place(size: NSSize(width: 600, height: 200), anchor: [])
        XCTAssertGreaterThanOrEqual(place.rect.minX, f.minX)
        XCTAssertLessThanOrEqual(place.rect.maxX, f.maxX)
    }

    func testAboveADockItRises() throws {
        let h = try hang(spans: [0...10_000], side: .above)
        let place = h.place(size: NSSize(width: 300, height: 200), anchor: ["notch"])
        XCTAssertEqual(place.rect.minY, h.line)
        XCTAssertEqual(place.attachment, .bottom)
        XCTAssertEqual(place.edge, .bottom)
    }

    /// Hanging from the top, the outline is square where it meets the bar and
    /// curves out into it on both sides.
    func testHangingFromTheTopCurvesIntoIt() {
        let rect = CGRect(x: 100, y: 100, width: 300, height: 200)
        let style = PanelStyle(radius: 20, filletRadius: 16, attachment: .top)
        XCTAssertEqual(style.filletCorners, .top)
        XCTAssertEqual(style.convexCorners, .bottom)
        let box = PanelGeometry.path(in: rect, style: style).boundingBoxOfPath
        XCTAssertEqual(box.minX, rect.minX - 16, accuracy: 0.5)
        XCTAssertEqual(box.maxX, rect.maxX + 16, accuracy: 0.5)
        XCTAssertEqual(box.maxY, rect.maxY, accuracy: 0.5, "nothing above the edge it hangs from")
    }

    func testTheLeastImportantWidgetsGiveWayFirst() throws {
        let config = try ShellConfig.parse(toml: """
        [[bar.right]]
        type = "clock"
        [[bar.right]]
        type = "battery"
        [[bar.right]]
        type = "ram"
        [[bar.right]]
        type = "script"
        command = "echo 3"
        icon_hex = "f487"
        [[bar.right]]
        type = "cpu"
        priority = 99
        """)
        let models = config.right.flatMap { WidgetFactory.make(spec: $0, theme: config.theme, bar: config.bar) }
            .map(\.model)
        let order = models.sorted { BarFit.priority($0) < BarFit.priority($1) }.map(\.spec.type)
        XCTAssertEqual(order, ["script", "ram", "battery", "clock", "cpu"])
    }

    /// The volume keys step on macOS's grid: sixteenths, or quarters of one.
    func testVolumeStepsLikeMacOS() {
        XCTAssertEqual(MediaKeys.stepped(0.5, by: 1, fine: false), 0.5625, accuracy: 0.0001)
        XCTAssertEqual(MediaKeys.stepped(0.5, by: -1, fine: false), 0.4375, accuracy: 0.0001)
        XCTAssertEqual(MediaKeys.stepped(0.5, by: 1, fine: true), 0.515625, accuracy: 0.0001)
        // off the grid (another app set it): onto the nearest step, then on
        XCTAssertEqual(MediaKeys.stepped(0.52, by: 1, fine: false), 0.5625, accuracy: 0.0001)
        XCTAssertEqual(MediaKeys.stepped(1, by: 1, fine: false), 1)
        XCTAssertEqual(MediaKeys.stepped(0.03, by: -1, fine: false), 0)
    }

    func testAnotherAppsTapInFrontOfTheMediaKeysIsSeen() {
        let me: pid_t = 100, mask = MediaKeys.mask
        let display = MediaKeys.Seen(pid: 200, mask: 0x4c00)
        // first in line: nothing to do
        XCTAssertNil(MediaKeys.inFront(of: me, mask: mask, in: [.init(pid: me, mask: mask), display], passing: []))
        // another app set its tap up again, in front of ours
        XCTAssertEqual(MediaKeys.inFront(of: me, mask: mask, in: [display, .init(pid: me, mask: mask)], passing: []), 200)
        // one listening only, one turned off, one not after the media keys: no matter
        let harmless: [MediaKeys.Seen] = [
            .init(pid: 300, mask: 0x4000, filters: false),
            .init(pid: 400, mask: 0x4000, enabled: false),
            .init(pid: 500, mask: 0x400),
            .init(pid: me, mask: mask),
        ]
        XCTAssertNil(MediaKeys.inFront(of: me, mask: mask, in: harmless, passing: []))
        // one that couldn't be passed is left be
        XCTAssertNil(MediaKeys.inFront(of: me, mask: mask, in: [display, .init(pid: me, mask: mask)], passing: [200]))
    }
}
