import AppKit
import CoreGraphics

/// kshell's own volume and brightness keys: the keyboard's volume up, down
/// and mute change the default output, and its brightness keys the display
/// under the mouse — and the key is kept from macOS, so macOS never puts up
/// its own HUD, and the bar shows the level instead (the notch's island, or a
/// card hanging from the bar).
///
/// Steps are macOS's: a sixteenth, or a quarter of that with ⌥⇧ held. What
/// can't be set here is left to macOS: an output whose volume can't be set (a
/// display's HDMI audio), a display whose brightness only answers DDC (most
/// monitors not made by Apple, which BetterDisplay and the like look after).
/// Needs Accessibility, which kshell has for its window work; without it the
/// keys stay macOS's. While kshell isn't running they're macOS's too.
///
/// Keeping the keys is the hard part. The tap that takes them runs on a
/// thread of its own, so a busy main thread can't make it late — macOS turns
/// a late tap off and hands the keys to its own HUD. And it is looked after:
/// every couple of seconds, and on waking, it is checked that it's still
/// there, still on, and still the first to see the keys. Another app taking
/// the same keys (BetterDisplay takes the brightness keys; it, and others,
/// set their taps up again after sleep or a display change) puts its tap in
/// front of kshell's and gets them first; then kshell's is set up again, in
/// front once more. That is what a restart of kshell used to do.
public final class MediaKeys {
    public static let shared = MediaKeys()

    /// The keys taken, as `[bar] volume_hud` and `brightness_hud` say.
    public private(set) var volume = false
    public private(set) var brightness = false

    /// A brightness key changed `display`'s brightness to the level given.
    /// On the main thread.
    var onBrightness: ((Float) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// The tap thread's run loop, so a tap can be taken down from outside.
    private var loop: CFRunLoop?
    private var guardian: Timer?
    private var wakes: [NSObjectProtocol] = []
    private var told = false
    /// Other apps' taps kshell's was set up again to get in front of; one it
    /// still sits behind after that can't be passed (a lower-level tap) and is
    /// left be, so the tap isn't set up over and over.
    private var overtaken: Set<pid_t> = []
    private var unpassable: Set<pid_t> = []

    /// The aux-control key codes in a system-defined event's `data1`.
    enum Key: Int {
        case soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
    }

    /// Some keyboards send brightness as plain key presses instead.
    private static let brightnessKeyCodes: [Int64: Key] = [144: .brightnessUp, 145: .brightnessDown]

    /// System-defined events (media, volume and brightness keys), and key
    /// presses for the keyboards that send brightness as one.
    static let mask: CGEventMask = (1 << 14) | (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)

    /// Take the volume keys, the brightness keys, both or neither.
    public func take(volume: Bool, brightness: Bool) {
        self.volume = volume
        self.brightness = brightness
        if volume || brightness {
            start()
        } else {
            stop()
        }
    }

    public func stop() {
        guardian?.invalidate()
        guardian = nil
        wakes.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        wakes = []
        tearDown()
    }

    private func start() {
        if guardian == nil {
            // looked after from now on: also what takes the keys the moment
            // Accessibility is granted, no restart needed
            let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.check() }
            timer.tolerance = 0.5
            RunLoop.main.add(timer, forMode: .common)
            guardian = timer
            let centre = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
                wakes.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    // other apps set their taps up again on waking, a moment later
                    for delay in [1.0, 4.0] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.check() }
                    }
                })
            }
        }
        if tap == nil { setUp() }
    }

    // MARK: the tap

    private func setUp() {
        guard AXIsProcessTrusted() else {
            if !told {
                told = true
                NSLog("kshell: volume and brightness keys stay macOS's until kshell has Accessibility (`kshell setup` asks)")
            }
            return
        }
        // where key events come into the window server: ahead of every
        // app's session-level tap
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.mask,
            callback: { _, type, event, info in
                guard let info else { return Unmanaged.passUnretained(event) }
                return Unmanaged<MediaKeys>.fromOpaque(info).takeUnretainedValue().handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            NSLog("kshell: volume and brightness keys stay macOS's (no Accessibility to watch them)")
            return
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        self.tap = tap
        self.source = source
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            let loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, source, .commonModes)
            self?.loop = loop
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "kshell media keys"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func tearDown() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let loop {
            if let source { CFRunLoopRemoveSource(loop, source, .commonModes) }
            CFRunLoopStop(loop)
        }
        tap = nil
        source = nil
        loop = nil
    }

    /// Set the tap up again, at the front of the line.
    private func again(_ why: String) {
        NSLog("kshell: taking the volume and brightness keys again (\(why))")
        tearDown()
        setUp()
    }

    /// Still there, still on, still first to see the keys?
    func check() {
        guard volume || brightness else { return }
        guard let tap else {
            setUp()
            return
        }
        guard CFMachPortIsValid(tap) else { return again("the tap was taken down") }
        if !CGEvent.tapIsEnabled(tap: tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
            if !CGEvent.tapIsEnabled(tap: tap) { return again("macOS turned the tap off") }
        }
        let taps = Self.taps().map(Seen.init)
        guard taps.contains(where: { $0.pid == getpid() && $0.mask == Self.mask }) else {
            return again("the tap went missing")
        }
        guard let first = Self.inFront(of: getpid(), mask: Self.mask, in: taps, passing: unpassable) else {
            overtaken = []
            return
        }
        if overtaken.contains(first) {
            // set up again in front of it and still behind: it's a tap kshell
            // can't get ahead of, and trying again won't change that
            unpassable.insert(first)
            NSLog("kshell: \(Self.name(of: first))'s tap sees the keys before kshell's and can't be passed")
            return
        }
        overtaken.insert(first)
        again("\(Self.name(of: first))'s tap had got in front")
    }

    /// A tap as the list of them has it.
    struct Seen: Equatable {
        var pid: pid_t
        var mask: CGEventMask
        var enabled: Bool
        /// It can keep events from those after it (not just listen).
        var filters: Bool

        init(pid: pid_t, mask: CGEventMask, enabled: Bool = true, filters: Bool = true) {
            self.pid = pid
            self.mask = mask
            self.enabled = enabled
            self.filters = filters
        }

        init(_ info: CGEventTapInformation) {
            self.init(pid: info.tappingProcess, mask: info.eventsOfInterest, enabled: info.enabled,
                      filters: info.options == .defaultTap)
        }
    }

    /// The first other app whose tap sees the media keys before ours and can
    /// keep them from it — an app listening only, or one turned off, can't —
    /// leaving out those that can't be passed.
    static func inFront(of me: pid_t, mask: CGEventMask, in taps: [Seen], passing unpassable: Set<pid_t>) -> pid_t? {
        guard let mine = taps.firstIndex(where: { $0.pid == me && $0.mask == mask }) else { return nil }
        return taps[..<mine].first { other in
            other.pid != me && other.enabled && other.filters && other.mask & (1 << 14) != 0
                && !unpassable.contains(other.pid)
        }?.pid
    }

    /// Every event tap, in the order events pass through them.
    static func taps() -> [CGEventTapInformation] {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count > 0 else { return [] }
        var list = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        guard CGGetEventTapList(count, &list, &count) == .success else { return [] }
        return Array(list.prefix(Int(count)))
    }

    private static func name(of pid: pid_t) -> String {
        NSRunningApplication(processIdentifier: pid)?.localizedName ?? "process \(pid)"
    }

    // MARK: the keys

    /// On the tap's thread: decides at once whether the key is kshell's, and
    /// acts on it there — CoreAudio and the display's brightness are safe
    /// off the main thread — so the tap is never late.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // macOS turns a late tap off; turn it back on
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        let key: Key
        let down: Bool
        let flags: CGEventFlags
        if type == .keyDown || type == .keyUp {
            guard let brightnessKey = Self.brightnessKeyCodes[event.getIntegerValueField(.keyboardEventKeycode)] else { return pass }
            key = brightnessKey
            down = type == .keyDown
            flags = event.flags
        } else {
            guard type.rawValue == 14, let data = Self.auxData(event) else { return pass }
            guard let aux = Key(rawValue: (data & 0xFFFF_0000) >> 16) else { return pass }
            key = aux
            down = (data & 0xFF00) >> 8 == 0xA
            flags = event.flags
        }
        let fine = flags.contains(.maskShift) && flags.contains(.maskAlternate)
        switch key {
        case .soundUp, .soundDown, .mute:
            guard volume, SystemAudio.canSetVolume() else { return pass }
            if down {
                switch key {
                case .soundUp: stepVolume(1, fine: fine)
                case .soundDown: stepVolume(-1, fine: fine)
                default: SystemAudio.setMuted(!SystemAudio.defaultOutput().muted)
                }
            }
        case .brightnessUp, .brightnessDown:
            guard brightness, let display = SystemBrightness.target() else { return pass }
            if down, let now = SystemBrightness.level(of: display) {
                let next = Self.stepped(now, by: key == .brightnessUp ? 1 : -1, fine: fine)
                SystemBrightness.set(next, on: display)
                DispatchQueue.main.async { [weak self] in self?.onBrightness?(next) }
            }
        }
        // down and up alike: macOS never sees it, so never shows its HUD
        return nil
    }

    /// A special key's event's data (its key and whether it's down), or nil
    /// for another system event. Read from the event's own fields, never
    /// through NSEvent: making one of Caps Lock's off the main thread is a trap
    /// in HIToolbox, and took kshell down with it.
    static func auxData(_ event: CGEvent) -> Int? {
        guard let subtype = CGEventField(rawValue: 99), let data1 = CGEventField(rawValue: 149),
              event.getIntegerValueField(subtype) == 8 else { return nil }
        return Int(event.getIntegerValueField(data1))
    }

    /// One step up or down, on macOS's grid of steps.
    static func stepped(_ level: Float, by delta: Int, fine: Bool) -> Float {
        let unit: Float = fine ? 1 / 64 : 1 / 16
        let next = ((level / unit).rounded() + Float(delta)) * unit
        return min(1, max(0, next))
    }

    private func stepVolume(_ delta: Int, fine: Bool) {
        let state = SystemAudio.defaultOutput()
        let next = Self.stepped(state.volume, by: delta, fine: fine)
        if next <= 0 {
            SystemAudio.setVolume(0)
            SystemAudio.setMuted(true)
        } else {
            // turning it up unmutes it
            SystemAudio.setVolume(next)
        }
    }
}
