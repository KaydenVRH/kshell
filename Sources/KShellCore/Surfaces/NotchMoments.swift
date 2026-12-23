import AppKit
import Combine
import CoreAudio
import SwiftUI

/// The notch's moments: with the bar cut as the notch, the island grows for a
/// moment to show what just happened — the next song, with its artwork; the
/// volume or the brightness as it's turned; a reminder coming due — and folds back into
/// the notch. Each is a card unfolding out of the notch, black as it is, the
/// wings stretching to meet it.
///
/// A moment never takes the keyboard, waits while a notification card or a
/// menu is up, and a second one of the same kind (the volume still turning)
/// updates the card that's showing rather than dealing another.
final class NotchMoments {
    enum Kind: Equatable { case track, volume, brightness, reminder }

    final class State: ObservableObject {
        @Published var kind: Kind = .track
        @Published var title = ""
        @Published var subtitle = ""
        @Published var artwork: NSImage?
        @Published var level: Double = 0
        @Published var muted = false
    }

    private let viewModel: BarViewModel
    /// A notification card is up: the moment waits its turn.
    private let busy: () -> Bool
    private let state = State()
    private var panel: OverlayPanel?
    private var showing: Kind?
    private var folding = false
    private var dismiss: DispatchWorkItem?
    private var watches: Set<AnyCancellable> = []
    private var started = false

    private var lastTrack: String?
    /// What a click on the reminder showing posts.
    private var reminderTap: String?
    private var volume: VolumeWatch?

    init(viewModel: BarViewModel, busy: @escaping () -> Bool) {
        self.viewModel = viewModel
        self.busy = busy
    }

    /// Only the notch's style has an island to grow; the volume and the
    /// brightness show in any style while kshell has their keys (macOS's own
    /// HUD is gone then).
    private func shows(_ kind: Kind) -> Bool {
        if kind == .volume && viewModel.appearance.ownsVolumeKeys { return true }
        if kind == .brightness && viewModel.appearance.ownsBrightnessKeys { return true }
        return viewModel.appearance.style == .notch
    }

    func start() {
        guard !started else { return }
        started = true
        let player = MusicPlayer.shared
        lastTrack = trackKey()
        player.$current.combineLatest(player.$chapterIndex)
            .receive(on: RunLoop.main)
            .dropFirst()
            .sink { [weak self] _, _ in
                // a beat later: the chapter and the title settle together
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self?.trackChanged() }
            }
            .store(in: &watches)

        volume = VolumeWatch { [weak self] level, muted in self?.volumeChanged(level, muted: muted) }
        MediaKeys.shared.onBrightness = { [weak self] level in self?.brightnessChanged(level) }

        for addOn in AddOns.all {
            addOn.momentsStarted { [weak self] title, subtitle, tap in self?.remind(title, subtitle, tap: tap) }
        }
    }

    func stop() {
        guard started else { return }
        started = false
        watches.removeAll()
        volume = nil
        MediaKeys.shared.onBrightness = nil
        AddOns.all.forEach { $0.momentsStopped() }
        hide(animated: false)
    }

    /// Show a moment now, for a look at it: `track` (what's playing),
    /// `volume` or `brightness` (where it is), or `reminder` with the rest as
    /// its text.
    func demo(_ payload: String) {
        let words = payload.split(separator: " ", maxSplits: 1).map(String.init)
        switch words.first ?? "" {
        case "track":
            showTrack()
        case "volume":
            let state = SystemAudio.defaultOutput()
            volumeChanged(state.volume, muted: state.muted)
        case "brightness":
            if let display = SystemBrightness.target(), let level = SystemBrightness.level(of: display) {
                brightnessChanged(level)
            }
        case "reminder":
            remind(words.count > 1 ? words[1] : "Something you wanted to remember", "due now", tap: nil)
        default: break
        }
    }

    // MARK: what happened

    private func trackKey() -> String? {
        let player = MusicPlayer.shared
        guard let current = player.current else { return nil }
        return current.path + "#\(player.chapterIndex ?? -1)"
    }

    private func trackChanged() {
        let key = trackKey()
        guard key != lastTrack else { return }
        let previous = lastTrack
        lastTrack = key
        let player = MusicPlayer.shared
        guard player.current != nil, player.isPlaying else { return }
        // A song coming on after nothing (the session restored at launch, or
        // playing from a stop) isn't a change of song; nor is an album's
        // chapters arriving a moment after it starts. Only one song giving
        // way to another is.
        guard let previous, let key else { return }
        let before = previous.split(separator: "#"), now = key.split(separator: "#")
        if before.first == now.first, before.last == "-1" || now.last == "-1" { return }
        showTrack()
    }

    /// The island shows what's playing.
    private func showTrack() {
        let player = MusicPlayer.shared
        guard let track = player.current else { return }
        let artwork = track.artworkPath.flatMap { NSImage(contentsOfFile: $0) }
        present(.track, seconds: 4.2) { state in
            state.title = player.playingTitle ?? track.title
            state.subtitle = player.chapter != nil ? track.displayTitle : track.artist
            state.artwork = artwork
        }
    }

    private func volumeChanged(_ level: Float, muted: Bool) {
        present(.volume, seconds: 1.6) { state in
            state.level = Double(level)
            state.muted = muted
        }
    }

    private func brightnessChanged(_ level: Float) {
        present(.brightness, seconds: 1.6) { state in
            state.level = Double(level)
            state.muted = false
        }
    }

    /// A reminder coming due; a click on it posts `tap`, if there is one.
    private func remind(_ title: String, _ subtitle: String, tap: String?) {
        reminderTap = tap
        present(.reminder, seconds: 6) { state in
            state.title = title
            state.subtitle = subtitle
        }
    }

    // MARK: the card

    private static func size(_ kind: Kind) -> NSSize {
        switch kind {
        case .track: NSSize(width: 400, height: 78)
        case .volume, .brightness: NSSize(width: 300, height: 48)
        case .reminder: NSSize(width: 400, height: 66)
        }
    }

    /// Show a moment of `kind`, filled in by `fill`; the same kind showing is
    /// updated in place and kept up a little longer.
    private func present(_ kind: Kind, seconds: TimeInterval, fill: @escaping (State) -> Void) {
        // the volume and the brightness always answer their keys; the rest
        // wait their turn
        let keyed = kind == .volume || kind == .brightness
        guard shows(kind), keyed || (!busy() && !OpenMenu.isOpen) else { return }
        if showing == kind, panel != nil, !folding {
            fill(state)
            keep(for: seconds)
            return
        }
        if panel != nil {
            // another kind is up: it folds away first
            hide(animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + OverlayPanel.hideDuration + 0.05) { [weak self] in
                self?.present(kind, seconds: seconds, fill: fill)
            }
            return
        }
        guard let screen = Self.notchScreen else { return }
        state.kind = kind
        fill(state)
        let view = NotchMomentView(state: state, viewModel: viewModel, onTap: { [weak self] in self?.tapped() })
        let panel: OverlayPanel
        if let hang = viewModel.hang(on: screen) {
            // the notch: out of it, black, the wings stretching to meet it
            panel = OverlayPanel(screen: screen, size: Self.size(kind), appearance: viewModel.appearance,
                                 takesKeyboard: false, hang: hang, anchor: ["notch"], content: AnyView(view))
        } else {
            // any other bar (only the volume and the brightness come here): a card just under
            // it, in the middle, opening the theme's way
            let line = viewModel.barHang?(screen)?.line ?? screen.frame.maxY - CGFloat(viewModel.appearance.height)
            panel = OverlayPanel(
                screen: screen, size: Self.size(kind), edge: .top,
                margin: screen.frame.maxY - line + 8, align: .center,
                appearance: viewModel.appearance, style: nil, glass: nil, takesKeyboard: false,
                content: AnyView(view.modifier(PanelSurface(viewModel: viewModel, edge: .top,
                                                            fallback: SheetShape(radius: 18, corners: .all))))
            )
        }
        self.panel = panel
        showing = kind
        folding = false
        panel.show(animated: true)
        keep(for: seconds)
    }

    private func keep(for seconds: TimeInterval) {
        dismiss?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide(animated: true) }
        dismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func hide(animated: Bool) {
        dismiss?.cancel()
        guard let panel else { return }
        folding = true
        self.panel = nil
        showing = nil
        panel.hide(animated: animated)
    }

    private func tapped() {
        switch showing {
        case .track: EventBus.post("media_center_toggle")
        case .reminder: if let tap = reminderTap { EventBus.post(tap) }
        default: break
        }
        hide(animated: true)
    }

    /// The display with the notch, or the main one.
    static var notchScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }
}

// MARK: - the volume, as it's turned

/// Calls back when the default output's volume or mute changes, following the
/// default output as it moves (headphones on, a display's speakers).
private final class VolumeWatch {
    private let changed: (Float, Bool) -> Void
    private var device: AudioDeviceID = 0
    private var last: (Float, Bool)?
    private let queue = DispatchQueue.main
    private lazy var onChange: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.read() }
    private lazy var onDevice: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.follow() }

    init(changed: @escaping (Float, Bool) -> Void) {
        self.changed = changed
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, onDevice)
        follow()
    }

    deinit {
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, onDevice)
        detach()
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput,
                                element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private var watched: [AudioObjectPropertyAddress] {
        [Self.address(kAudioDevicePropertyVolumeScalar),
         Self.address(kAudioDevicePropertyVolumeScalar, element: 1),
         Self.address(kAudioDevicePropertyMute)]
    }

    private func follow() {
        detach()
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr else { return }
        device = id
        for var watch in watched where AudioObjectHasProperty(device, &watch) {
            AudioObjectAddPropertyListenerBlock(device, &watch, queue, onChange)
        }
        // what it's at now is where it starts, not a change
        let state = SystemAudio.defaultOutput()
        last = (state.volume, state.muted)
    }

    private func detach() {
        guard device != 0 else { return }
        for var watch in watched where AudioObjectHasProperty(device, &watch) {
            AudioObjectRemovePropertyListenerBlock(device, &watch, queue, onChange)
        }
        device = 0
    }

    private func read() {
        let state = SystemAudio.defaultOutput()
        if let last, abs(last.0 - state.volume) < 0.002, last.1 == state.muted { return }
        last = (state.volume, state.muted)
        changed(state.volume, state.muted)
    }
}

// MARK: - what the island shows

struct NotchMomentView: View {
    @ObservedObject var state: NotchMoments.State
    @ObservedObject var viewModel: BarViewModel
    let onTap: () -> Void
    @State private var arrived = false

    private var font: String { viewModel.appearance.fontFamily }
    private var accent: Color { viewModel.theme.accent?.color ?? .white }
    private var highlight: Color { viewModel.theme.highlight?.color ?? accent }
    private var foreground: Color { viewModel.theme.foreground?.color ?? .white }
    private var dim: Color { viewModel.theme.dim?.color ?? .gray }

    var body: some View {
        Group {
            switch state.kind {
            case .track: track
            case .volume: volume
            case .brightness: brightness
            case .reminder: reminder
            }
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onAppear { withAnimation(.kBouncy.delay(0.1)) { arrived = true } }
    }

    private var track: some View {
        HStack(spacing: 13) {
            ZStack {
                if let artwork = state.artwork {
                    Image(nsImage: artwork).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                        .id(ObjectIdentifier(artwork))
                        .transition(.opacity)
                } else {
                    ZStack {
                        accent.opacity(0.2)
                        Image(systemName: "music.note").font(.system(size: 18, weight: .semibold)).foregroundColor(accent)
                    }
                }
            }
            .frame(width: 50, height: 50)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .shadow(color: accent.opacity(0.45), radius: 10)
            .animation(.easeInOut(duration: 0.35), value: state.artwork.map(ObjectIdentifier.init))
            .scaleEffect(arrived ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 3) {
                Text("NOW PLAYING")
                    .font(.custom(font, size: 9).weight(.bold))
                    .foregroundColor(accent)
                // the next song in while this one is still up: its name swaps
                // in place, and the cover dissolves
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.title)
                        .font(.custom(font, size: 14).weight(.semibold))
                        .foregroundColor(foreground)
                        .lineLimit(1)
                    Text(state.subtitle)
                        .font(.custom(font, size: 11))
                        .foregroundColor(dim)
                        .lineLimit(1)
                }
                .id(state.title + state.subtitle)
                .transition(.blurSwap)
            }
            .animation(.kLayout, value: state.title + state.subtitle)
            Spacer(minLength: 0)
            Equaliser(playing: true, color: highlight)
        }
    }

    private var volume: some View {
        let level = state.muted ? 0 : state.level
        let symbol = state.muted || level == 0 ? "speaker.slash.fill"
            : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        return meter(symbol: symbol, level: level, label: state.muted ? "muted" : "\(Int((level * 100).rounded()))")
    }

    private var brightness: some View {
        let level = state.level
        return meter(symbol: level < 0.5 ? "sun.min.fill" : "sun.max.fill", level: level,
                     label: "\(Int((level * 100).rounded()))")
    }

    /// A level as it's turned: its symbol, the bar filling, the number.
    private func meter(symbol: String, level: Double, label: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(accent)
                .frame(width: 22)
                .contentTransition(.symbolEffect(.replace))
                .animation(.kSelect, value: symbol)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(LinearGradient(colors: [accent, highlight], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, geo.size.width * level))
                        .shadow(color: accent.opacity(0.6), radius: 6)
                }
            }
            .frame(height: 6)
            .animation(.spring(response: 0.3, dampingFraction: 0.82), value: level)
            Text(label)
                .rolls(label)
                .font(.custom(font, size: 12).weight(.semibold).monospacedDigit())
                .foregroundColor(foreground)
                .frame(width: 42, alignment: .trailing)
        }
    }

    private var reminder: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(accent.opacity(0.18))
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent, highlight)
                    .rotationEffect(.degrees(arrived ? 0 : -24))
            }
            .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.subtitle.uppercased())
                    .font(.custom(font, size: 9).weight(.bold))
                    .foregroundColor(accent)
                Text(state.title)
                    .rolls(state.title)
                    .font(.custom(font, size: 13.5).weight(.semibold))
                    .foregroundColor(foreground)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }
}
