import Combine
import TOMLKit
import XCTest
@testable import KShellCore

final class PolishTests: XCTestCase {
    /// The grid's rows as SwiftUI's adaptive columns fit them, so ↑ and ↓ land
    /// on the cell above and below.
    func testLauncherGridColumns() {
        XCTAssertEqual(LauncherView.columns(in: 600), 4)
        // four cells and their gaps exactly, then a point short of it
        XCTAssertEqual(LauncherView.columns(in: 4 * 104 + 3 * 14 + 36), 4)
        XCTAssertEqual(LauncherView.columns(in: 4 * 104 + 3 * 14 + 35), 3)
        XCTAssertEqual(LauncherView.columns(in: 20), 1)
    }

    /// A widget told what it already says (a clock ticking inside the same
    /// minute) doesn't have the bar drawn again.
    func testWidgetOnlyPublishesChanges() {
        let model = WidgetFactory.baseModel(WidgetSpec(type: "clock", raw: TOMLTable()), theme: Theme(), icon: "x")
        var changes = 0
        let watch = model.objectWillChange.sink { changes += 1 }
        model.label = "12:00"
        model.label = "12:00"
        model.icon = "x"
        XCTAssertEqual(changes, 1)
        model.label = "12:01"
        XCTAssertEqual(changes, 2)
        XCTAssertEqual(model.label, "12:01")
        watch.cancel()
    }

    func testHiddenAppsStayOutOfTheLauncher() {
        XCTAssertFalse(AppCatalog.items().contains { $0.name.hasPrefix(".") })
    }

    /// The bar's slide arrives, and going away doesn't swing back into view.
    func testBarSlideSettles() {
        var slide = SpringValue(0)
        slide.target = 1
        for _ in 0..<240 { slide.advance(by: 1.0 / 120, spring: .barReveal) }
        XCTAssertTrue(slide.isSettled)
        slide.target = 0
        var lowest = 1.0
        for _ in 0..<240 {
            slide.advance(by: 1.0 / 120, spring: .barHide)
            lowest = min(lowest, slide.value)
        }
        XCTAssertTrue(slide.isSettled)
        XCTAssertGreaterThan(lowest, -0.01)
    }
}
