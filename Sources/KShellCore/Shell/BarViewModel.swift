import AppKit
import Foundation
import SwiftUI

/// Holds the live appearance and widget runtimes for the bar. One instance is
/// shared by every display's panel.
public final class BarViewModel: ObservableObject {
    /// The bar as its style cuts it: what every display's bar is built from.
    @Published public var appearance: BarConfig
    /// The bar as the config has it, before its style is applied.
    public private(set) var configured: BarConfig
    /// A style being tried on (in the bar deck) instead of the config's.
    public private(set) var tryingOn: BarStyle?
    @Published public var theme: Theme
    /// Set while the frame is on: launchers then take their glass from the
    /// frame's surface and curve into it. Nil when the frame is off.
    @Published public var panelSurface: PanelSurfaceSettings?
    /// Hands out a piece of the frame's glass for a display, when the frame is on.
    public var makeGlass: ((NSScreen) -> SurfaceGlass?)?
    /// How panels hang from the bar on a display, when they unfold out of it.
    var barHang: ((NSScreen) -> BarHang?)?
    /// Where panels hang from the bar on each display (screen x, fillets
    /// included): the bar leaves its trim and outline off there, so panel and
    /// bar read as one piece.
    @Published private(set) var openings: [String: [ClosedRange<CGFloat>]] = [:]
    /// Notch: how far the wings must reach on each display (screen x), to meet
    /// whatever is hanging from them.
    @Published private(set) var wingReach: [String: ClosedRange<CGFloat>] = [:]
    private var hanging: [String: [AnyHashable: ClosedRange<CGFloat>]] = [:]

    /// Where a panel should hang on `screen`: only with the bar cut as the
    /// notch, whose panels unfold out of it; with any other bar they open the
    /// usual way, in the theme's own manner.
    func hang(on screen: NSScreen) -> BarHang? {
        guard appearance.menusUnfold, appearance.style == .notch else { return nil }
        return barHang?(screen)
    }

    /// Each display's bar giving a little as a panel folds back into it: the
    /// notch's wings watch for it to change.
    @Published private(set) var absorbed: [String: Int] = [:]

    func absorb(display: String) { absorbed[display, default: 0] += 1 }

    /// `owner` hangs from the bar on `display` across `range` (nil: it has
    /// gone). The notch's wings widen to meet it.
    func hangs(display: String, owner: AnyHashable, across range: ClosedRange<CGFloat>?) {
        var requests = hanging[display] ?? [:]
        requests[owner] = range
        hanging[display] = requests
        let all = Array(requests.values)
        let union = all.dropFirst().reduce(all.first) { reach, next in
            reach.map { min($0.lowerBound, next.lowerBound)...max($0.upperBound, next.upperBound) }
        }
        // quick, so the wings are there before the panel has spread
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) {
            wingReach[display] = union
            openings[display] = all
        }
    }

    @Published public var left: [WidgetRuntime]
    @Published public var center: [WidgetRuntime]
    @Published public var right: [WidgetRuntime]
    /// The audio visualiser, when it is drawn inside the bar (behind the
    /// widgets) rather than along the bottom of the screen.

    /// Names of the widgets switched off with `widget_toggle`. Held here, not
    /// on the widgets, so it outlives a config reload rebuilding them.
    private var switchedOff: Set<String> = []

    public init(config: ShellConfig) {
        configured = config.bar
        appearance = config.bar.style.shape(config.bar)
        theme = config.theme
        Hud.update(for: config.theme)
        Arcane.update(for: config.theme)
        Neon.update(for: config.theme)
        Eclipse.update(for: config.theme)
        Abyss.update(for: config.theme)
        Forge.update(for: config.theme)
        Frost.update(for: config.theme)
        Phosphor.update(for: config.theme)
        Sakura.update(for: config.theme)
        Tempest.update(for: config.theme)
        Obsidian.update(for: config.theme)
        Solitude.update(for: config.theme)
        Calm.update(for: config.theme)
        Dusk.update(for: config.theme)
        Astral.update(for: config.theme)
        left = []
        center = []
        right = []
        build(from: config)
    }

    /// Replace all widget runtimes from a new config.
    public func apply(_ config: ShellConfig) {
        stopAll()
        configured = config.bar
        // a style tried on and then kept is just the config's now
        if tryingOn == config.bar.style { tryingOn = nil }
        appearance = (tryingOn ?? config.bar.style).shape(config.bar)
        theme = config.theme
        // Switching to the HUD theme boots it, once, across every display.
        if Hud.update(for: config.theme) { HudBoot.play() }
        if Arcane.update(for: config.theme) { ArcaneCast.play() }
        if Neon.update(for: config.theme) { NeonBoot.play() }
        if Eclipse.update(for: config.theme) { EclipseTotality.play() }
        if Abyss.update(for: config.theme) { AbyssDive.play() }
        if Forge.update(for: config.theme) { ForgeIgnite.play() }
        if Frost.update(for: config.theme) { FrostFreeze.play() }
        if Phosphor.update(for: config.theme) { PhosphorBoot.play() }
        if Sakura.update(for: config.theme) { SakuraGust.play() }
        if Tempest.update(for: config.theme) { TempestStrike.play() }
        if Obsidian.update(for: config.theme) { ObsidianFuse.play() }
        if Solitude.update(for: config.theme) { SolitudeSweep.play() }
        if Calm.update(for: config.theme) { CalmWash.play() }
        if Dusk.update(for: config.theme) { DuskFall.play() }
        if Astral.update(for: config.theme) { AstralWeave.play() }
        build(from: config)
    }

    /// Try `style` on in place of the config's; nil takes it off again. The
    /// bars are rebuilt by whoever asked.
    public func tryOn(_ style: BarStyle?) {
        tryingOn = style
        appearance = (style ?? configured.style).shape(configured)
    }

    /// The outline a launcher anchored to `edge` should use, or nil when the
    /// frame is off and the panel draws its own surface.
    public func panelStyle(for edge: OverlayEdge) -> PanelStyle? {
        guard let panelSurface else { return nil }
        return panelStyle(for: edge, surface: panelSurface)
    }

    /// The theme's outline on `surface`'s corners, frame or no frame.
    public func panelStyle(for edge: OverlayEdge, surface panelSurface: PanelSurfaceSettings) -> PanelStyle {
        PanelStyle(
            radius: panelSurface.radius,
            filletRadius: panelSurface.filletRadius,
            // a floating panel isn't fastened to the frame
            attachment: PanelTimelines.floats(theme) ? .none : edge.attachment,
            cut: Neon.isNeon(theme) ? Neon.panelCut : 0,
            notch: Arcane.isArcane(theme) ? Arcane.panelNotch : 0,
            hud: Hud.isHud(theme) ? Hud.panelChamfer : 0,
            bite: Eclipse.isEclipse(theme) ? Eclipse.panelBite : 0,
            ripple: Abyss.isAbyss(theme) ? Abyss.panelRipple : 0,
            step: Forge.isForge(theme) ? Forge.panelStep : 0,
            facet: Frost.isFrost(theme) ? Frost.panelFacet : 0,
            bulge: Phosphor.isPhosphor(theme) ? Phosphor.panelBulge : 0,
            petal: Sakura.isSakura(theme) ? Sakura.panelPetal : 0,
            bolt: Tempest.isTempest(theme) ? Tempest.panelBolt : 0,
            fracture: Obsidian.isObsidian(theme) ? Obsidian.panelFracture : 0,
            fold: Solitude.isSolitude(theme) ? Solitude.panelFold : 0,
            limb: Dusk.isDusk(theme) ? Dusk.panelLimb : 0,
            flare: Astral.isAstral(theme) ? Astral.panelFlare : 0
        )
    }

    private func build(from config: ShellConfig) {
        left = config.left.flatMap { WidgetFactory.make(spec: $0, theme: config.theme, bar: config.bar) }
        center = config.center.flatMap { WidgetFactory.make(spec: $0, theme: config.theme, bar: config.bar) }
        right = config.right.flatMap { WidgetFactory.make(spec: $0, theme: config.theme, bar: config.bar) }
        applySwitchedOff()
        startAll()
    }

    /// Switch the widgets named `name` on or off; nil flips them.
    public func setWidget(_ name: String, on: Bool?) {
        let on = on ?? switchedOff.contains(name)
        if on { switchedOff.remove(name) } else { switchedOff.insert(name) }
        applySwitchedOff()
    }

    private func applySwitchedOff() {
        for runtime in left + center + right {
            let off = runtime.model.name.map(switchedOff.contains) ?? false
            if runtime.model.switchedOff != off { runtime.model.switchedOff = off }
        }
    }

    private func startAll() {
        for runtime in left + center + right { runtime.start() }
    }

    private func stopAll() {
        for runtime in left + center + right { runtime.stop() }
    }

    public func stop() {
        stopAll()
    }
}
