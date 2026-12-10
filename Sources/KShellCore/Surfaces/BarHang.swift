import AppKit
import SwiftUI

// MARK: - where panels hang from the bar

/// Where a panel hangs from the bar on one display: the bar's free edge, where
/// along it the bar's surface runs (so a panel can curve into it), and where
/// its widgets are. Panels unfold out of the bar from here — a menu out of the
/// widget it belongs to, quickshell-style — rather than dropping into the
/// middle of the screen.
public struct BarHang {
    public enum Side { case below, above }

    /// Below a bar across the top; above a dock.
    var side: Side
    /// The screen's y of the bar's free edge, the one panels meet.
    var line: CGFloat
    /// Where along that edge the bar's surface runs (screen x): a panel that
    /// fits within one curves into it; one that doesn't floats just clear.
    var spans: [ClosedRange<CGFloat>]
    /// Notch: the wings widen to meet whatever hangs from them, so every panel
    /// is attached.
    var stretches: Bool
    /// Notch: panels are as black as the wings they grow out of.
    var black: Bool
    /// The display's notch, in screen x.
    var notch: ClosedRange<CGFloat>?
    /// The bar's own extent along its edge.
    var bar: ClosedRange<CGFloat>
    var screen: NSScreen
    /// Which display, for the notch's wings to know which requests are theirs.
    var display: String
    /// How far a panel's fillets reach into the bar.
    var fillet: CGFloat = 16
    /// Tell the bar `owner` hangs from it across `range` (nil: it has gone),
    /// so it leaves its trim off there and the wings widen to meet it.
    var occupy: ((ObjectIdentifier, ClosedRange<CGFloat>?) -> Void)?
    /// A panel has folded all the way back in: the bar gives a little with it.
    var absorb: (() -> Void)?

    /// How far a panel that can't attach rests off the bar.
    static let gap: CGFloat = 6

    /// The notch's hang for a panel of another app (kbrowse): worked out from
    /// the config and the display as the bar does it — the bar isn't in that
    /// app — and telling the running shell to stretch its wings to meet the
    /// panel, and to take its knock as it folds back in. Nil unless the bar
    /// is cut as the notch, the only bar its menus unfold from.
    static func remote(on screen: NSScreen, appearance bar: BarConfig) -> BarHang? {
        guard bar.style == .notch, bar.menusUnfold else { return nil }
        let shown = BarPanel.frame(for: screen, appearance: bar)
        let width = BarPanel.notchWidth(for: screen, config: bar)
        let middle = screen.frame.midX
        let display = BarPanel.displayKey(screen)
        let process = ProcessInfo.processInfo.processIdentifier
        return BarHang(
            side: .below, line: shown.minY + 3, spans: [], stretches: true, black: true,
            notch: width > 0 ? (middle - width / 2)...(middle + width / 2) : nil,
            bar: shown.minX...shown.maxX, screen: screen, display: display,
            occupy: { owner, range in
                let who = "\(process)-\(owner.hashValue)"
                let span = range.map { "\(Int($0.lowerBound.rounded(.down))) \(Int($0.upperBound.rounded(.up)))" } ?? "-"
                _ = IPCClient.send("bar_hang \(display) \(who) \(span)")
            },
            absorb: { _ = IPCClient.send("bar_absorb \(display)") }
        )
    }

    /// A widget's extent along the bar, by its type or name (`clock`,
    /// `bluetooth`, `now_playing`), or the notch's for `notch`.
    func anchor(_ key: String?) -> ClosedRange<CGFloat>? {
        guard let key else { return nil }
        if key == "notch" { return notch ?? (bar.middle - 20)...(bar.middle + 20) }
        return BarAnchors.shared.extent(of: key, on: screen)
    }

    /// The first of `keys` the bar has.
    func anchor(_ keys: [String]) -> ClosedRange<CGFloat>? {
        for key in keys { if let found = anchor(key) { return found } }
        return nil
    }

    /// Where a panel of `size` unfolding out of `anchor` goes: its rectangle,
    /// whether it meets the bar, and the slit it grows out of.
    func place(size proposed: NSSize, anchor keys: [String]) -> HangPlacement {
        // whole points: a fractional height (a menu sized as a share of the
        // screen) left its top edge part of a pixel off the bar's, and the
        // desktop showed through that sliver along the seam
        let size = NSSize(width: proposed.width.rounded(), height: proposed.height.rounded())
        let screenFrame = screen.frame
        let from = anchor(keys) ?? (stretches ? anchor("notch") : nil)
        let middle = from?.middle ?? bar.middle
        let edgeRoom: CGFloat = 6
        func clamp(_ x: CGFloat) -> CGFloat {
            min(max(x, screenFrame.minX + edgeRoom), screenFrame.maxX - edgeRoom - size.width)
        }
        var x = clamp(middle - size.width / 2)
        var attached = stretches
        if !attached {
            let need = size.width + fillet * 2
            if spans.contains(where: { $0.lowerBound <= x - fillet && x + size.width + fillet <= $0.upperBound }) {
                attached = true
            } else if let span = spans.filter({ $0.length >= need })
                .min(by: { abs($0.middle - middle) < abs($1.middle - middle) }) {
                // slide along the bar until it's under its surface
                x = min(max(x, span.lowerBound + fillet), span.upperBound - fillet - size.width)
                attached = true
            }
        }
        let gap = attached ? 0 : Self.gap
        let y = side == .below ? line - gap - size.height : line + gap
        let rect = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)

        // the slit it folds down out of: nearly its full width (it drops far
        // more than it spreads), about what it unfolds out of
        let width = max(min(from.map { $0.length } ?? 0, rect.width), rect.width * 0.82)
        let mid = min(max(middle, rect.minX + width / 2), rect.maxX - width / 2)
        let low = mid - width / 2
        let high = mid + width / 2
        let seed = NSRect(x: low, y: side == .below ? rect.maxY - 2 : rect.minY,
                          width: high - low, height: 2)
        return HangPlacement(rect: rect, attached: attached, seed: seed, side: side)
    }
}

/// Where one panel hangs: see `BarHang.place`.
struct HangPlacement {
    var rect: NSRect
    /// It meets the bar, curving into it; otherwise it floats just clear.
    var attached: Bool
    /// The slit along the bar it grows out of.
    var seed: NSRect
    var side: BarHang.Side

    var edge: OverlayEdge { side == .below ? .top : .bottom }
    var attachment: PanelAttachment { attached ? (side == .below ? .top : .bottom) : .none }
}

// MARK: - where the widgets are

/// Where each widget sits on screen, so a panel can unfold out of the one it
/// belongs to. Widgets register a probe view; its position is read when a
/// panel opens, so nothing has to follow it as the bar lays out.
final class BarAnchors {
    static let shared = BarAnchors()

    private struct Entry {
        let keys: [String]
        weak var view: NSView?
    }
    private var entries: [Entry] = []

    func register(_ view: NSView, keys: [String]) {
        entries.removeAll { $0.view == nil || $0.view === view }
        entries.append(Entry(keys: keys, view: view))
    }

    func unregister(_ view: NSView) {
        entries.removeAll { $0.view == nil || $0.view === view }
    }

    /// The widget's extent along the bar on `screen`, if it's showing there.
    func extent(of key: String, on screen: NSScreen) -> ClosedRange<CGFloat>? {
        rect(of: key, on: screen).map { $0.minX...$0.maxX }
    }

    func rect(of key: String, on screen: NSScreen) -> NSRect? {
        for entry in entries where entry.keys.contains(key) {
            guard let view = entry.view, let window = view.window, window.isVisible,
                  window.screen?.frame == screen.frame, view.bounds.width > 0 else { continue }
            return window.convertToScreen(view.convert(view.bounds, to: nil))
        }
        return nil
    }
}

/// A widget's anchor: an empty view behind it, registered by its keys.
struct AnchorProbe: NSViewRepresentable {
    let keys: [String]

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.keys = keys
        return view
    }

    func updateNSView(_ view: ProbeView, context: Context) {
        if view.keys != keys {
            view.keys = keys
            view.register()
        }
    }

    final class ProbeView: NSView {
        var keys: [String] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { BarAnchors.shared.unregister(self) } else { register() }
        }

        func register() {
            guard window != nil else { return }
            BarAnchors.shared.register(self, keys: keys)
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

// MARK: - a panel's own glass

private struct PanelGlassProvidedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The panel's window draws the glass (cut to its outline, fillets and
    /// all), so the content mustn't draw its own.
    var panelGlassProvided: Bool {
        get { self[PanelGlassProvidedKey.self] }
        set { self[PanelGlassProvidedKey.self] = newValue }
    }
}

extension ClosedRange where Bound == CGFloat {
    var length: CGFloat { upperBound - lowerBound }
    var middle: CGFloat { (lowerBound + upperBound) / 2 }
}

// MARK: - the bar leaves its edge to what hangs from it

/// Where panels hang from this bar, for its trims and outlines to stop short
/// of them.
struct BarOpenings: Equatable {
    var ranges: [ClosedRange<CGFloat>] = []
    /// The bar window's left end on screen.
    var originX: CGFloat = 0
    /// The bar's edge that panels meet is its bottom (a bar across the top).
    var atBottom = true
}

private struct BarOpeningsKey: EnvironmentKey {
    static let defaultValue = BarOpenings()
}

extension EnvironmentValues {
    var barOpenings: BarOpenings {
        get { self[BarOpeningsKey.self] }
        set { self[BarOpeningsKey.self] = newValue }
    }
}

/// A mask that keeps everything but a thin band along the bar's free edge
/// wherever a panel hangs from it: the trim, the outline and the hairline
/// stop there, so the panel reads as the bar carrying on.
struct OpeningsMask: View {
    @Environment(\.barOpenings) private var openings
    var band: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            let left = geo.frame(in: .global).minX
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                guard !openings.ranges.isEmpty else { return }
                // cut out, fading in and out at the ends rather than stopping
                // square
                context.blendMode = .destinationOut
                let soft: CGFloat = 14
                for range in openings.ranges {
                    let x0 = range.lowerBound - openings.originX - left - soft
                    let x1 = range.upperBound - openings.originX - left + soft
                    let y = openings.atBottom ? size.height - band : 0
                    let edge = soft / max(x1 - x0, 1)
                    let fade = Gradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .white, location: edge),
                        .init(color: .white, location: 1 - edge), .init(color: .clear, location: 1),
                    ])
                    context.fill(Path(CGRect(x: x0, y: y, width: x1 - x0, height: band)),
                                 with: .linearGradient(fade, startPoint: CGPoint(x: x0, y: y), endPoint: CGPoint(x: x1, y: y)))
                }
            }
        }
    }
}

extension View {
    /// Leave this off along the bar's edge where panels hang.
    func leavesOpenings(band: CGFloat = 5) -> some View {
        mask(OpeningsMask(band: band))
    }
}

// MARK: - the contents arrive once it's open

/// Whether a hanging panel's contents are showing: not while it unfolds or
/// folds away — the panel opens empty, and its contents drop in once it's
/// all the way down.
final class PanelReveal: ObservableObject {
    @Published var shown = false
}

/// A hanging panel's contents: kept laid out (so the keyboard can find a
/// field the moment the panel opens) but unseen until the panel is open,
/// then dropped in from the bar with a little bounce, and gone the moment it
/// starts to fold away.
struct PanelRevealView: View {
    @ObservedObject var reveal: PanelReveal
    /// The bar is above (a panel hanging below it), or below (a dock's).
    let fromAbove: Bool
    let content: AnyView

    var body: some View {
        content
            .opacity(reveal.shown ? 1 : 0)
            .scaleEffect(reveal.shown ? 1 : 0.95, anchor: fromAbove ? .top : .bottom)
            .offset(y: reveal.shown ? 0 : (fromAbove ? -14 : 14))
            .animation(reveal.shown ? .spring(response: 0.36, dampingFraction: 0.58)
                                    : .easeIn(duration: 0.07), value: reveal.shown)
    }
}
