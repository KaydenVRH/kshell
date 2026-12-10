import XCTest
@testable import KShellCore

final class BarFitTests: XCTestCase {
    private func models() throws -> [WidgetModel] {
        let config = try ShellConfig.parse(toml: """
        [[bar.right]]
        type = "battery"
        [[bar.right]]
        type = "script"
        command = "true"
        icon_hex = "f487"
        """)
        return config.right.flatMap { WidgetFactory.make(spec: $0, theme: config.theme, bar: config.bar) }.map(\.model)
    }

    /// A widget that goes while the pointer is over it never hears the pointer
    /// leave; the bar mustn't stay frozen waiting for it.
    func testAWidgetThatVanishesUnderThePointerDoesntFreezeTheFit() throws {
        let all = try models()
        let (vanishing, other) = (all[1], all[0])
        vanishing.label = "12"
        other.label = "100%"
        let fit = BarFit()
        fit.hover(vanishing, true)
        vanishing.hidden = true
        let poolWith = BarFit.Pool(name: "right", keys: ["right"],
                                   runtimes: all.map { model in StaticRuntime(model: model) })
        fit.room(50, for: poolWith)
        fit.ideal("right", 200, in: poolWith)
        let settled = expectation(description: "settled")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { settled.fulfill() }
        wait(for: [settled], timeout: 1)
        XCTAssertTrue(fit.isCollapsed(other), "the fit went on without the vanished widget")
    }
}

/// A widget runtime that does nothing, holding a model.
private final class StaticRuntime: WidgetRuntime {
    let model: WidgetModel
    init(model: WidgetModel) { self.model = model }
    func start() {}
    func stop() {}
}
