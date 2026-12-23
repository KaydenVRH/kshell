import Foundation
import QuartzCore
import SwiftUI

/// Observable state for one rendered widget. Runtimes mutate this; SwiftUI
/// views observe it and re-render.
public final class WidgetModel: ObservableObject {
    /// What it shows. Set to something new, the bar rolls over to it and the
    /// widgets beside it slide to make room; set to what it already is (a
    /// clock ticking inside the same minute), the bar isn't redrawn at all.
    public var icon: String? {
        get { shown.icon }
        set { show(\.icon, newValue) }
    }
    public var label: String {
        get { shown.label }
        set { show(\.label, newValue) }
    }
    public var iconColor: RGBA? {
        get { shown.iconColor }
        set { show(\.iconColor, newValue) }
    }
    public var labelColor: RGBA? {
        get { shown.labelColor }
        set { show(\.labelColor, newValue) }
    }

    private struct Shown {
        var icon: String?
        var label: String
        var iconColor: RGBA?
        var labelColor: RGBA?
    }

    @Published private var shown: Shown
    private let born = CACurrentMediaTime()
    /// A widget filling in for the first time, as the bar is built, is just
    /// there: a bar rebuilt by a reload shouldn't unpack itself every time.
    private static let settling: CFTimeInterval = 1.5

    private func show<Value: Equatable>(_ part: WritableKeyPath<Shown, Value>, _ value: Value) {
        guard shown[keyPath: part] != value else { return }
        guard CACurrentMediaTime() - born > Self.settling, !Motion.reduced else {
            shown[keyPath: part] = value
            return
        }
        // already inside an animation of the widget's own (the workspaces'
        // pill gliding): that one carries it
        withAnimation(animates ?? .kRoll) { shown[keyPath: part] = value }
    }

    /// The animation changes to this widget run on, when not the usual roll.
    var animates: Animation?
    @Published public var iconFont: String?
    @Published public var action: (() -> Void)?
    /// Scrolling over the widget: the vertical distance, in points (positive
    /// is up / away from you). See `BarScroll`.
    public var onScroll: ((Double) -> Void)?
    /// When true the widget takes no space in the bar (like sketchybar's
    /// `drawing=off`), e.g. a workspace with no windows that isn't focused.
    @Published public var hidden: Bool
    /// Switched off by `widget_toggle <name>`. Kept apart from `hidden`, which
    /// the widget itself drives (a workspace hiding when it empties).
    @Published public var switchedOff = false
    /// The one item of its kind that is current — the focused workspace. The bar
    /// draws a pill behind it that glides from item to item.
    @Published public var active = false

    /// Horizontal breathing room contributed by this widget.
    public var paddingX: Double
    /// Icons and labels are separated by this gap.
    public var spacing: Double
    /// Spacers stretch to push siblings apart.
    public var flexible: Bool

    public let spec: WidgetSpec

    public init(
        spec: WidgetSpec,
        icon: String? = nil,
        label: String = "",
        flexible: Bool = false,
        paddingX: Double = 4,
        spacing: Double = 4
    ) {
        self.spec = spec
        shown = Shown(icon: icon, label: label)
        self.flexible = flexible
        self.paddingX = paddingX
        self.spacing = spacing
        self.hidden = false
    }

    /// The widget's `name`, which `widget_toggle` and friends address it by.
    public var name: String? { spec.string("name") }

    public var isEmpty: Bool {
        (icon?.isEmpty ?? true) && label.isEmpty && !flexible
    }
}

/// A running widget instance: owns a model and drives updates.
public protocol WidgetRuntime: AnyObject {
    var model: WidgetModel { get }
    func start()
    func stop()
}

public extension WidgetRuntime {
    func stop() {}
}

/// Convenience base for widgets that need nothing on start/stop.
open class StaticWidgetRuntime: WidgetRuntime {
    public let model: WidgetModel

    public init(model: WidgetModel) {
        self.model = model
    }

    open func start() {}
    open func stop() {}
}
