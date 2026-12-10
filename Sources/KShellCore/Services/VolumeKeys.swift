import AppKit
import CoreGraphics

/// kshell's own volume keys: the keyboard's volume up, down and mute change
/// the default output here, and the key is kept from macOS — so macOS never
/// puts up its own volume HUD, and the bar shows the level instead (the
/// notch's island, or a card hanging from the bar).
///
/// Steps are macOS's: a sixteenth, or a quarter of that with ⌥⇧ held. An
/// output whose volume can't be set (a display's HDMI audio) is left to
/// macOS. Needs Accessibility, which kshell has for its window work; without
/// it the keys stay macOS's. While kshell isn't running they're macOS's too.
public final class VolumeKeys {
    public static let shared = VolumeKeys()

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// Waiting for Accessibility: tried again every few seconds, so the keys
    /// are taken the moment it's granted, no restart needed.
    private var retry: Timer?
    private var told = false

    /// The key changed the volume (the bar shows it).
    var onChange: (() -> Void)?

    /// The aux-control key codes in a system-defined event's `data1`.
    private enum Key: Int {
        case soundUp = 0, soundDown = 1, mute = 7
    }

    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        guard AXIsProcessTrusted() else {
            if !told {
                told = true
                NSLog("kshell: volume keys stay macOS's until kshell has Accessibility (`kshell setup` asks)")
            }
            if retry == nil {
                retry = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
                    guard AXIsProcessTrusted() else { return }
                    self?.retry?.invalidate()
                    self?.retry = nil
                    self?.start()
                }
            }
            return false
        }
        // NSEvent.EventType.systemDefined: media and volume keys arrive as these
        let mask = CGEventMask(1 << 14)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info in
                guard let info else { return Unmanaged.passUnretained(event) }
                return Unmanaged<VolumeKeys>.fromOpaque(info).takeUnretainedValue().handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            NSLog("kshell: volume keys stay macOS's (no Accessibility to watch them)")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    public func stop() {
        retry?.invalidate()
        retry = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // macOS turns a slow tap off; turn it back on
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return pass }
        let data = ns.data1
        guard let key = Key(rawValue: (data & 0xFFFF_0000) >> 16) else { return pass }
        guard SystemAudio.canSetVolume() else { return pass }
        let down = (data & 0xFF00) >> 8 == 0xA
        if down {
            let fine = ns.modifierFlags.contains(.shift) && ns.modifierFlags.contains(.option)
            switch key {
            case .soundUp: step(1, fine: fine)
            case .soundDown: step(-1, fine: fine)
            case .mute: SystemAudio.setMuted(!SystemAudio.defaultOutput().muted)
            }
            onChange?()
        }
        // down and up alike: macOS never sees it, so never shows its HUD
        return nil
    }

    /// One step up or down, on macOS's grid of steps.
    static func stepped(_ volume: Float, by delta: Int, fine: Bool) -> Float {
        let unit: Float = fine ? 1 / 64 : 1 / 16
        let next = ((volume / unit).rounded() + Float(delta)) * unit
        return min(1, max(0, next))
    }

    private func step(_ delta: Int, fine: Bool) {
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
