import Foundation

/// Parts of kshell that aren't in its repo: panels for tools of your own that
/// nobody else has. They're compiled in from a folder linked at
/// `Sources/KShellCore/AddOns` (git ignores it), which Package.swift notices
/// and answers with `KSHELL_ADDONS`; that folder then provides
/// `makeAddOns()`. Without it, kshell is everything else, as it ships.
protocol AddOn: AnyObject {
    /// The events it answers (`kshell trigger …`), observed once at launch.
    func observe() -> [NSObjectProtocol]
    /// Make its panels again, with the menus (the config or the displays changed).
    func rebuild(viewModel: BarViewModel)
    /// Put its panels away (a full-screen app came forward).
    func hideAll()
    /// A bar widget for this config `type`, or nil if it isn't one of its own.
    func widgets(spec: WidgetSpec, theme: Theme) -> [WidgetRuntime]?
    /// Its widgets that are little switches, sharing a pill with the others.
    var switchWidgets: Set<String> { get }
    /// Its widgets that keep their label in compact bar styles.
    var labelledWidgets: Set<String> { get }
    /// Its widgets a notification card hangs under, before the clock.
    var notificationAnchors: [String] { get }
    /// The keys `kshell setup` suggests for AeroSpace: (key, event).
    var keys: [(String, String)] { get }
    /// The notch's moments started: `remind` shows a reminder coming due
    /// (title, subtitle, and the event a click on it posts).
    func momentsStarted(remind: @escaping (_ title: String, _ subtitle: String, _ tap: String?) -> Void)
    func momentsStopped()
}

extension AddOn {
    func observe() -> [NSObjectProtocol] { [] }
    func rebuild(viewModel: BarViewModel) {}
    func hideAll() {}
    func widgets(spec: WidgetSpec, theme: Theme) -> [WidgetRuntime]? { nil }
    var switchWidgets: Set<String> { [] }
    var labelledWidgets: Set<String> { [] }
    var notificationAnchors: [String] { [] }
    var keys: [(String, String)] { [] }
    func momentsStarted(remind: @escaping (_ title: String, _ subtitle: String, _ tap: String?) -> Void) {}
    func momentsStopped() {}
}

enum AddOns {
    /// The add-ons compiled in, made once.
    static let all: [AddOn] = {
        #if KSHELL_ADDONS
        return makeAddOns()
        #else
        return []
        #endif
    }()
}
