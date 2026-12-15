import CoreGraphics
import Foundation

/// The displays' brightness, through DisplayServices — the private framework
/// macOS's own brightness keys and Control Centre go through. It dims the
/// built-in display and Apple's own (Studio Display, Pro Display XDR); other
/// monitors only answer DDC, and are left to macOS or BetterDisplay.
///
/// Safe from any thread.
public enum SystemBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias Can = @convention(c) (CGDirectDisplayID) -> Bool

    private static let framework = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let get: Get? = symbol("DisplayServicesGetBrightness")
    private static let put: Set? = symbol("DisplayServicesSetBrightness")
    private static let can: Can? = symbol("DisplayServicesCanChangeBrightness")

    private static func symbol<T>(_ name: String) -> T? {
        guard let framework, let found = dlsym(framework, name) else { return nil }
        return unsafeBitCast(found, to: T.self)
    }

    /// Whether `display`'s brightness can be set here.
    public static func canChange(_ display: CGDirectDisplayID) -> Bool {
        guard let can, get != nil, put != nil else { return false }
        return can(display)
    }

    /// The display a brightness key is for: the one under the mouse, if it
    /// can be dimmed here; otherwise the built-in one, unless the mouse is on
    /// a display that can't be (a DDC monitor's own keys belong to whoever
    /// looks after it); nil when there's none to dim.
    public static func target() -> CGDirectDisplayID? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &displays, &count) == .success else { return nil }
        let online = displays.prefix(Int(count)).filter { CGDisplayIsActive($0) != 0 }
        if let mouse = CGEvent(source: nil)?.location {
            var under = CGDirectDisplayID(0)
            var found: UInt32 = 0
            if CGGetDisplaysWithPoint(mouse, 1, &under, &found) == .success, found > 0 {
                return canChange(under) ? under : nil
            }
        }
        return online.first { CGDisplayIsBuiltin($0) != 0 && canChange($0) } ?? online.first(where: canChange)
    }

    /// `display`'s brightness, 0…1.
    public static func level(of display: CGDirectDisplayID) -> Float? {
        guard let get else { return nil }
        var value: Float = 0
        return get(display, &value) == 0 ? value : nil
    }

    public static func set(_ level: Float, on display: CGDirectDisplayID) {
        _ = put?(display, min(max(level, 0), 1))
    }
}
