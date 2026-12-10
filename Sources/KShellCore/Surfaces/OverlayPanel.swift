import AppKit
import QuartzCore
import SwiftUI

/// The screen edge an overlay panel is anchored to — the edge it grows out of.
public enum OverlayEdge: Sendable {
    /// Rises out of the bottom edge of the screen (top corners rounded).
    case bottom
    /// Grows out of the left edge of the screen (trailing corners rounded).
    case leading
    /// Grows out of the right edge of the screen (leading corners rounded).
    case trailing
    /// Drops out of the top edge — or, with a margin, from under the bar — so it
    /// reads as extending from the bar (bottom corners rounded).
    case top

    /// The corners a sheet on this edge rounds convexly.
    var sheetCorners: SheetShape.Corners {
        switch self {
        case .bottom: return .top
        case .leading: return .trailing
        case .trailing: return .leading
        case .top: return .bottom
        }
    }
}

/// Where a panel sits along the screen edge it is anchored to.
public enum OverlayAlign: Sendable {
    case leading, center, trailing
}

/// A reusable, key-capable panel that grows out of a screen edge.
///
/// Opening is a fluid morph rather than a slide: the panel starts as a small
/// pill resting on the edge it is anchored to and swells into its full size —
/// widening about its centre and reaching away from the edge — with its outline
/// and its glass travelling with it. The content is laid out at its final size
/// and anchored to that same edge, so the growing outline *reveals* it instead
/// of reflowing it.
///
/// The morph is two springs (see `PanelMotion`): one widening the pill along
/// its edge, one reaching it out — the outward one bounces a little past the
/// resting size and settles back. A spring keeps its velocity, so reversing a
/// panel half-way turns it around instead of restarting it.
///
/// The morph is stepped frame by frame rather than handed to Core Animation.
/// That is deliberate: when the frame is on, this panel's glass lives on the
/// frame's surface (see `SurfaceGlass`), and the window server renders that blur
/// from model geometry — so an animating view frame or mask would not move it.
/// Stepping keeps the glass and the content locked together.
///
/// The bounce needs room past the panel, so while it moves the window carries
/// some slack on the side it grows toward; once it is at rest the window
/// shrinks back to exactly the panel, so no invisible margin is left to swallow
/// clicks meant for the app behind it.
public final class OverlayPanel: NSPanel {
    /// Roughly how long a panel takes to fold away, for callers that wait on it.
    static let hideDuration: TimeInterval = 0.34
    /// How far the content drifts in behind the growing outline.
    private static let contentDrift: CGFloat = 26
    /// How far the pill reaches along the edge, and out from it.
    private static let seedLength: CGFloat = 300
    private static let seedDepth: CGFloat = 44

    private let shownFrame: NSRect
    private let edge: OverlayEdge
    private let size: NSSize
    private let style: PanelStyle?
    /// Hanging from the bar: where, and whether it meets it (see `BarHang`).
    private let hang: BarHang?
    private let placement: HangPlacement?
    /// Room either side of the panel for its fillets, which reach past it into
    /// the bar.
    private let pad: CGFloat
    /// The panel's own glass, cut to its whole outline, fillets and all: with
    /// the frame off there's no surface to borrow, and the notch's panels are
    /// as black as it is.
    private var ownGlass: NSView?
    private var ownEffect: NSVisualEffectView?
    private var ownTint: NSView?
    private let ownMask = CAShapeLayer()
    /// The theme's chrome fades out towards the edge it hangs from, so no
    /// outline runs along the bar or down the sides into the fillets.
    private let chromeMask = CAGradientLayer()
    /// The content's own backgrounds fade into the bar over the last few
    /// points, so a lighter pane doesn't draw a line where the panel meets it.
    private let contentMask = CAGradientLayer()
    /// Hanging from the bar, the panel opens empty: its contents drop in
    /// once it's all the way down, and leave before it folds away.
    private let reveal = PanelReveal()
    /// The bar's tint and whether it frosts, for the panel's own glass.
    private let appearanceTint: RGBA
    private let blurs: Bool
    private let makeGlass: ((NSScreen) -> SurfaceGlass?)?
    private let targetScreen: NSScreen
    /// Whether the panel takes the keyboard. Launchers do; a notification popup
    /// must not, or it would interrupt whatever is being typed when it appears.
    private let takesKeyboard: Bool
    /// The outline to step while the frame is off: same rounding, no fillets.
    private let fallbackStyle: PanelStyle
    /// In the middle of the screen rather than at an edge.
    private let centered: Bool

    /// The window's content: the panel (`container`, masked to its outline) and,
    /// over it unmasked, the light its theme's timeline throws.
    private let root = NSView()
    private let container = NSView()
    private let mask = CAShapeLayer()
    /// Neon and Arcane panels come and go on their own timeline (see
    /// `PanelTimeline`); made when the panel opens, so it follows the theme.
    private var timeline: PanelTimeline?
    /// A wash of colour over the content, inside the outline (a CRT running
    /// white as it collapses, a spell glowing as it implodes).
    private let bloom = CALayer()
    private weak var host: NSView?
    /// The Stark HUD's brackets and scanlines, over the content.
    private var chrome: ThemeChrome?
    private var glass: SurfaceGlass?
    private lazy var motion = PanelMotion(screen: targetScreen, hanging: hang != nil)
    /// The window's origin on screen: the shown frame's, or the slack frame's
    /// while the panel is moving.
    private var windowOrigin: CGPoint
    private var activationObserver: NSObjectProtocol?
    public private(set) var isShown = false

    public init(
        screen: NSScreen,
        size: NSSize,
        edge: OverlayEdge = .bottom,
        margin: CGFloat = 0,
        /// Where a left/right-anchored panel sits vertically: `.leading` is the
        /// top of the screen, `.trailing` the bottom.
        vertical: OverlayAlign = .center,
        /// The distance from the top/bottom edge when `vertical` is not centred.
        /// Defaults to `margin`.
        verticalMargin: CGFloat? = nil,
        align: OverlayAlign = .center,
        appearance: BarConfig = BarConfig(),
        style: PanelStyle? = nil,
        glass: ((NSScreen) -> SurfaceGlass?)? = nil,
        takesKeyboard: Bool = true,
        /// In the middle of the screen, free of any edge, rather than at
        /// `edge`: `edge` then only says which way the panel opens.
        centered: Bool = false,
        /// Hang from the bar instead, unfolding out of the first of `anchor`
        /// the bar has (a widget's type or name, or `notch`).
        hang: BarHang? = nil,
        anchor: [String] = [],
        content: AnyView
    ) {
        let screenFrame = screen.frame
        let placement = hang?.place(size: size, anchor: anchor)
        // Line a top-anchored panel up with the bar's content.
        let inset = CGFloat(appearance.paddingX)
        func alignedX(_ width: CGFloat) -> CGFloat {
            switch align {
            case .leading: return screenFrame.minX + inset
            case .trailing: return screenFrame.maxX - inset - width
            case .center: return screenFrame.midX - width / 2
            }
        }
        var x: CGFloat
        var y: CGFloat
        switch edge {
        case .bottom:
            x = alignedX(size.width)
            y = screenFrame.minY + margin
        case .top:
            // `margin` is the distance from the screen's top edge (the bar's
            // height), so the panel's top sits flush against the bar's bottom.
            x = alignedX(size.width)
            y = screenFrame.maxY - margin - size.height
        case .leading:
            x = screenFrame.minX + margin
            y = Self.verticalY(vertical, inset: verticalMargin ?? margin, size: size, screen: screenFrame)
        case .trailing:
            x = screenFrame.maxX - margin - size.width
            y = Self.verticalY(vertical, inset: verticalMargin ?? margin, size: size, screen: screenFrame)
        }
        // A floating panel rests a little off the frame (and off the bar,
        // when it hangs from the top of a side).
        var gap = CGVector.zero
        if centered {
            // the middle of what the bar leaves, a touch high of the true centre
            x = (screenFrame.midX - size.width / 2).rounded()
            y = (screenFrame.midY - size.height / 2 - MenuSize.barAllowance / 2 + 6).rounded()
        } else if PanelTimelines.floating {
            let g = PanelTimelines.floatGap
            switch edge {
            case .bottom: gap.dy = g
            case .top: gap.dy = -g
            case .leading, .trailing:
                gap.dx = edge == .leading ? g : -g
                if vertical == .leading { gap.dy = -g } else if vertical == .trailing { gap.dy = g }
            }
        }
        // The window always sits at its final spot; only the content grows.
        self.shownFrame = placement?.rect
            ?? NSRect(x: x + gap.dx, y: y + gap.dy, width: size.width, height: size.height)
        self.windowOrigin = shownFrame.origin
        self.targetScreen = screen
        self.edge = placement?.edge ?? edge
        self.size = size
        self.hang = hang
        self.placement = placement
        self.pad = placement?.attached == true ? (hang?.fillet ?? 0) + 1 : 0
        self.makeGlass = glass
        self.appearanceTint = appearance.background
        self.blurs = appearance.blur
        self.takesKeyboard = takesKeyboard
        self.centered = centered && hang == nil
        let fallback = style
            ?? PanelStyle(radius: SheetShape.defaultRadius, filletRadius: 0, attachment: .none,
                          cut: Neon.active ? Neon.panelCut : 0,
                          notch: Arcane.active ? Arcane.panelNotch : 0,
                          hud: Hud.active ? Hud.panelChamfer : 0,
                          bite: Eclipse.active ? Eclipse.panelBite : 0,
                          ripple: Abyss.active ? Abyss.panelRipple : 0,
                          step: Forge.active ? Forge.panelStep : 0,
                          facet: Frost.active ? Frost.panelFacet : 0,
                          bulge: Phosphor.active ? Phosphor.panelBulge : 0,
                          petal: Sakura.active ? Sakura.panelPetal : 0,
                          bolt: Tempest.active ? Tempest.panelBolt : 0,
                          fracture: Obsidian.active ? Obsidian.panelFracture : 0,
                          fold: Solitude.active ? Solitude.panelFold : 0,
                          limb: Dusk.active ? Dusk.panelLimb : 0)
        self.fallbackStyle = fallback
        if let placement, let hang {
            // meeting the bar, it curves into it; otherwise it's free all round
            var hanging = style ?? fallback
            hanging.attachment = placement.attachment
            hanging.filletRadius = placement.attached ? hang.fillet : 0
            self.style = hanging
        } else {
            self.style = style
        }

        // Never activating, keyboard or not. A popup that doesn't take the
        // keyboard must not activate the app when clicked, or a stray
        // notification would steal the front from a terminal. And one that
        // does takes it as a key window of an inactive app, the way Spotlight
        // does: asking macOS to activate a background app from a keybind is
        // refused as often as not (activation is cooperative now), and an
        // inactive app's ordinary window can't become key — so the panel came
        // up while the keys went on to the terminal.
        let styleMask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]

        super.init(
            contentRect: shownFrame,
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )

        // Light themes need a light appearance, or their panels keep the dark
        // system material under a light tint and the content's adaptive colours
        // stay pale on a pale surface.
        self.appearance = appearance.background.vibrancyAppearance
        // Above the surface holder and the bar's content window.
        level = WindowLevel.overlay
        isOpaque = false
        backgroundColor = .clear
        // The media centre has no shadow, and these should read as the same
        // surface as it does — a shadow made them look like a separate window.
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        // A keyboard panel must become key on a click anywhere in it. With this
        // left on, clicking the body of a launcher never made the panel key, so
        // nothing inside it could take focus.
        becomesKeyOnlyIfNeeded = !takesKeyboard
        // No `.fullScreenAuxiliary`: the panels step aside for full-screen apps.
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]

        // The container is what morphs — the window stays put — and it is masked
        // to the current outline so the content is revealed by the growing shape.
        container.wantsLayer = true
        mask.fillColor = NSColor.black.cgColor
        container.layer?.mask = mask

        // hanging from the bar, the window draws the glass (see `ownGlass`),
        // and the contents wait for the panel to open
        let host = NSHostingView(rootView: hang == nil ? content
                                 : AnyView(PanelRevealView(reveal: reveal, fromAbove: placement?.side != .above,
                                                           content: AnyView(content.environment(\.panelGlassProvided, true)))))
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = []
        container.addSubview(host)
        self.host = host
        // The trademark themes draw their own chrome over the content —
        // except over the notch's black panels: they're the island grown, as
        // black as the wings they hang from, and a theme's glaze and rim over
        // them read as a different, warmer slab hung off the notch.
        var chrome: ThemeChrome? = Hud.active ? HudChromeView(frame: .zero)
            : Arcane.active ? ArcaneChromeView(frame: .zero)
            : Neon.active ? NeonChromeView(frame: .zero)
            : Eclipse.active ? EclipseChromeView(frame: .zero)
            : Abyss.active ? AbyssChromeView(frame: .zero)
            : Forge.active ? ForgeChromeView(frame: .zero)
            : Frost.active ? FrostChromeView(frame: .zero)
            : Phosphor.active ? PhosphorChromeView(frame: .zero)
            : Sakura.active ? SakuraChromeView(frame: .zero)
            : Tempest.active ? TempestChromeView(frame: .zero)
            : Obsidian.active ? ObsidianChromeView(frame: .zero)
            : Solitude.active ? SolitudeChromeView(frame: .zero)
            : Dusk.active ? DuskChromeView(frame: .zero)
            : Calm.active ? CalmChromeView(frame: .zero) : nil
        if hang?.black == true { chrome = nil }
        if let chrome {
            container.addSubview(chrome)
            self.chrome = chrome
        }
        bloom.backgroundColor = NSColor.white.cgColor
        bloom.opacity = 0
        container.layer?.addSublayer(bloom)
        root.wantsLayer = true
        root.addSubview(container)
        contentView = root
        if pad > 0 {
            // room for the fillets either side
            let padded = shownFrame.insetBy(dx: -pad, dy: 0)
            setFrame(padded, display: false)
            windowOrigin = padded.origin
        }

        motion.onStep = { [weak self] pose in
            self?.apply(pose)
        }

        motion.onSettle = { [weak self] open in
            guard let self else { return }
            if open {
                // At rest: the window is exactly the panel again.
                self.setSlack(false)
            } else if !self.isShown {
                self.finishHide() // a no-op once it is already gone
            }
        }
        apply(.closed)
    }

    /// How far the panel travels out from its edge.
    private var travel: CGFloat {
        (edge == .top || edge == .bottom)
            ? size.height - seedFrame.height
            : size.width - seedFrame.width
    }

    /// The window while the panel moves: the shown frame, plus room for the
    /// jelly — out from the edge, and a little on both sides along it.
    private var slackFrame: NSRect {
        var room = Jelly.slack(travel: travel)
        if let extra = timeline?.slack ?? PanelTimelines.slack {
            room = (max(room.out, extra.out), max(room.side, extra.side))
        }
        var frame = shownFrame
        // A floating panel swells about its centre rather than out of its
        // edge, so it overshoots toward the edge too: without room there its
        // near side is clipped by the window until it settles back.
        let back = PanelTimelines.floating ? room.out : 0
        switch edge {
        case .bottom, .top:
            frame.size.height += room.out + back
            frame.origin.y -= edge == .top ? room.out : back
            frame = frame.insetBy(dx: -room.side, dy: 0)
        case .leading, .trailing:
            frame.size.width += room.out + back
            frame.origin.x -= edge == .trailing ? room.out : back
            frame = frame.insetBy(dx: 0, dy: -room.side)
        }
        return frame
    }

    /// Give the window room to bounce, or take it away again.
    private func setSlack(_ on: Bool) {
        let target = (on ? slackFrame : shownFrame).insetBy(dx: -pad, dy: 0)
        guard frame != target else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setFrame(target, display: false)
        windowOrigin = target.origin
        if timeline != nil { applyTimeline() } else { apply(motion.pose) }
        CATransaction.commit()
    }

    /// The vertical position for a left/right-anchored panel.
    private static func verticalY(
        _ vertical: OverlayAlign,
        inset: CGFloat,
        size: NSSize,
        screen: NSRect
    ) -> CGFloat {
        switch vertical {
        case .leading: return screen.maxY - inset - size.height
        case .trailing: return screen.minY + inset
        case .center: return screen.midY - size.height / 2
        }
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    /// A key that went all the way up the responder chain unclaimed.
    ///
    /// That is the panel's content without the keyboard: the hosting view lost
    /// first responder, or SwiftUI's focus never landed. AppKit would beep, and
    /// keep beeping at every key until the panel closed. Instead give the
    /// hosting view the keyboard, ask the content to focus itself, and deliver
    /// the key again once it has — once, so a key nothing binds still beeps.
    private var retried: NSEvent?

    public override func noResponder(for eventSelector: Selector) {
        guard eventSelector == #selector(NSResponder.keyDown(with:)), takesKeyboard, isShown,
              let host, let event = NSApp.currentEvent, event.type == .keyDown,
              retried !== event else {
            super.noResponder(for: eventSelector)
            return
        }
        retried = event
        if firstResponder !== host { makeFirstResponder(host) }
        NotificationCenter.default.post(name: .kshellPanelRefocus, object: self)
        // SwiftUI applies the focus on its next update.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard let self, self.isShown, self.isKeyWindow else { return }
            self.sendEvent(event)
        }
    }

    public override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    public var isPresented: Bool { isShown }

    /// The pill the panel starts as: resting on the anchored edge, centred along
    /// it, so growing it out is symmetric.
    private var seedFrame: NSRect {
        // hanging from the bar: the widget's own slit along it
        if let placement { return placement.seed }
        switch edge {
        case .bottom:
            let length = min(size.width, Self.seedLength)
            return NSRect(x: shownFrame.midX - length / 2, y: shownFrame.minY,
                          width: length, height: min(size.height, Self.seedDepth))
        case .top:
            let length = min(size.width, Self.seedLength)
            let depth = min(size.height, Self.seedDepth)
            return NSRect(x: shownFrame.midX - length / 2, y: shownFrame.maxY - depth,
                          width: length, height: depth)
        case .leading:
            let length = min(size.height, Self.seedLength)
            return NSRect(x: shownFrame.minX, y: shownFrame.midY - length / 2,
                          width: min(size.width, Self.seedDepth), height: length)
        case .trailing:
            let length = min(size.height, Self.seedLength)
            let depth = min(size.width, Self.seedDepth)
            return NSRect(x: shownFrame.maxX - depth, y: shownFrame.midY - length / 2,
                          width: depth, height: length)
        }
    }

    public func show(animated: Bool) {
        guard !isShown else { return }
        isShown = true

        // Take a piece of the frame's glass, if the frame is providing it —
        // unless it's the notch's, which is black like the notch.
        glass = hang?.black == true ? nil : makeGlass?(targetScreen)
        if let hang, glass == nil { makeOwnGlass(black: hang.black) }
        if let hang, placement?.attached == true {
            // the bar leaves its edge to it (and the notch's wings widen to
            // meet it)
            // the notch's wings reach well past the fillets, so their own
            // rounded ends (NotchWings' radius) don't start turning until the
            // fillet has curved away: one flat edge, the panel flowing out of it
            let reach = hang.fillet + (hang.stretches ? 13 + 14 : 0)
            hang.occupy?(ObjectIdentifier(self), (shownFrame.minX - reach)...(shownFrame.maxX + reach))
        }
        if !isVisible { apply(.closed) }
        setSlack(animated)
        Motion.reveal()

        if takesKeyboard {
            takeKeyboard()
        } else {
            // A notification card appears without taking anything: no key
            // window, no app activation, so typing carries on undisturbed.
            orderFrontRegardless()
        }

        guard animated else {
            motion.jump(open: true)
            return
        }
        // Grow on the next run loop turn: a morph started in the same turn the
        // window is first ordered front is skipped.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isShown else { return }
            // hanging from the bar, every theme unfolds it out of the bar;
            // the theme's own entrance is for the menus in the middle
            if self.hang == nil, let timeline = PanelTimelines.make(screen: self.targetScreen, centred: self.centered) {
                self.timeline = timeline
                self.root.layer?.addSublayer(timeline.lights)
                timeline.onStep = { [weak self] in self?.applyTimeline() }
                timeline.onSettle = { [weak self] open in
                    guard let self else { return }
                    if open {
                        self.setSlack(false)
                    } else if !self.isShown {
                        self.finishHide()
                    }
                }
                timeline.open()
            } else {
                self.motion.animate(open: true)
            }
            if let chrome = self.chrome {
                chrome.powerOn()
                if Hud.active { HudChromeView.flicker(self.host?.layer) }
                if Neon.active { Neon.strike(self.host?.layer) }
            }
        }
    }

    public func hide(animated: Bool) {
        guard isShown else { return }
        isShown = false
        // the contents go first, at once — the window just stops drawing
        // them (`hostAlpha` below); asking SwiftUI to fade a whole menu out
        // stalled the fold's first frames — then it folds away empty
        // (the bar keeps its edge open, and the wings their reach, until the
        // panel has folded all the way back into it: see `finishHide`)

        guard animated else {
            finishHide()
            return
        }
        // Interrupting an opening bounce: it may still be past the panel.
        setSlack(true)
        if let timeline {
            timeline.close()
        } else {
            motion.animate(open: false)
        }
        chrome?.powerOff()
        // The spring hides it when it settles; this only covers a display that
        // stopped ticking (asleep, unplugged) half-way.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            guard let self, !self.isShown, self.isVisible else { return }
            self.finishHide()
        }
    }

    public func toggle(animated: Bool) {
        isShown ? hide(animated: animated) : show(animated: animated)
    }

    /// Put this panel in front and make it the key window — without the app
    /// becoming active, which a non-activating panel doesn't need. Re-assert
    /// on the next turns (see `reassertKey`), and again if the app does
    /// become active, say from a click on the bar.
    private func takeKeyboard() {
        reassertKey()
        if activationObserver == nil {
            activationObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.reassertKey()
            }
        }
    }

    /// Order the panel front and make it key, retrying briefly.
    ///
    /// Window ordering can also land a frame late, and a key window that is
    /// asked for before the window is on screen is silently refused — which
    /// leaves an active shell with no key window, the state that beeps at every
    /// keystroke. Keep asking for a few turns until it takes.
    private func reassertKey(attempt: Int = 0) {
        guard isShown, takesKeyboard else { return }
        makeKeyAndOrderFront(nil)
        makeKey()
        guard !isKeyWindow, attempt < 6 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.reassertKey(attempt: attempt + 1)
        }
    }

    /// Whether the panel is going with its fold (rather than all at once).
    private var animated: Bool { motion.isMoving || timeline != nil }

    private func finishHide() {
        guard isVisible else { return }
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
        glass?.park()
        glass = nil
        hang?.occupy?(ObjectIdentifier(self), nil)
        // folded back in: the bar takes it with a little give
        if animated { hang?.absorb?() }
        orderOut(nil)
        // Back to the pill, off screen, ready for the next opening.
        timeline?.reset()
        timeline?.lights.removeFromSuperlayer()
        timeline = nil
        bloom.opacity = 0
        motion.jump(open: false)
        setSlack(false)
        // The app the keys came from never stopped being the active one, so
        // they go straight back to it once this key window is gone.
    }

    /// The panel's own glass: frosted (or black, for the notch) and tinted,
    /// masked to the whole outline so it carries on into the fillets.
    private func makeOwnGlass(black: Bool) {
        guard ownGlass == nil else { return }
        let holder = NSView(frame: root.bounds)
        holder.wantsLayer = true
        holder.autoresizingMask = [.width, .height]
        ownMask.fillColor = NSColor.black.cgColor
        holder.layer?.mask = ownMask
        if !black && blurs {
            let effect = NSVisualEffectView(frame: holder.bounds)
            effect.material = .hudWindow
            effect.blendingMode = .behindWindow
            effect.state = .active
            holder.addSubview(effect)
            ownEffect = effect
        }
        // the bar's own tint over the frost, as its own view so AppKit keeps
        // it above the effect view
        let tint = NSView(frame: holder.bounds)
        tint.wantsLayer = true
        tint.layer?.backgroundColor = (black ? NSColor.black : NSColor(
            srgbRed: CGFloat(appearanceTint.r), green: CGFloat(appearanceTint.g),
            blue: CGFloat(appearanceTint.b), alpha: CGFloat(appearanceTint.a))).cgColor
        holder.addSubview(tint)
        ownTint = tint
        root.addSubview(holder, positioned: .below, relativeTo: container)
        ownGlass = holder
    }

    /// Put the panel where the springs have it: a pill swelling out of the
    /// edge, then jelly once it has arrived.
    private func apply(_ pose: PanelPose) {
        let seed = seedFrame
        func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        let alongX = edge == .top || edge == .bottom
        let tx = alongX ? pose.along : pose.reach
        let ty = alongX ? pose.reach : pose.along
        let grown = NSRect(
            x: mix(seed.minX, shownFrame.minX, tx),
            y: mix(seed.minY, shownFrame.minY, ty),
            width: mix(seed.width, shownFrame.width, tx),
            height: mix(seed.height, shownFrame.height, ty)
        )
        // all the way down: in come the contents
        if hang != nil, isShown, pose.reach >= 0.999, !reveal.shown { reveal.shown = true }
        // hanging from the bar, a gentler jelly as it lands
        let wobble = hang == nil ? pose.wobble : pose.wobble * 0.8
        let rect = Jelly.shape(grown, edge: edge, wobble: wobble, travel: travel)
        // Hanging from the bar it never fades: it's the bar, folding down and
        // back up into itself, and the outline is all that moves. A panel
        // that faded as it folded away stopped looking like part of the bar.
        let solid = hang != nil
        place(
            rect,
            style: style ?? fallbackStyle,
            squash: wobble != 0,
            // (hanging, the contents drop in on their own once it's open)
            drift: solid ? 0 : (1 - pose.reach) * Self.contentDrift,
            hostAlpha: solid ? (isShown ? 1 : 0) : Motion.ramp(min(pose.reach, pose.along + 0.2), from: 0.1, to: 0.65),
            glassFade: solid ? 1 : Motion.ramp(pose.reach, from: 0, to: 0.3),
            chromeAlpha: solid ? 1 : Motion.ramp(pose.reach, from: 0.2, to: 0.7)
        )
    }

    /// Put the panel where its theme's timeline has it.
    private func applyTimeline() {
        guard let timeline else { return }
        let frame = timeline.layout(full: shownFrame, edge: edge, style: style ?? fallbackStyle)
        place(
            frame.rect,
            style: frame.style,
            squash: frame.squash,
            drift: 0,
            hostAlpha: frame.hostAlpha,
            glassFade: frame.glassFade,
            chromeAlpha: frame.chromeAlpha
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bloom.frame = container.bounds
        bloom.backgroundColor = frame.bloomColour.cgColor
        bloom.opacity = Float(frame.bloom)
        CATransaction.commit()
        timeline.placeLights(rect: frame.rect.offsetBy(dx: -windowOrigin.x, dy: -windowOrigin.y), edge: edge)
    }

    /// Put the panel's outline, content, chrome and glass at `rect`.
    ///
    /// Everything is set to its model value each tick rather than animated: the
    /// window server renders an effect view's blur from the layer's model
    /// geometry, so an animated frame or mask would leave the glass behind.
    private func place(
        _ rect: NSRect,
        style: PanelStyle,
        squash: Bool,
        drift: CGFloat,
        hostAlpha: CGFloat,
        glassFade: CGFloat,
        chromeAlpha: CGFloat
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        // The container is the panel's rect in the window's coordinates.
        let local = NSRect(
            x: rect.minX - windowOrigin.x,
            y: rect.minY - windowOrigin.y,
            width: rect.width,
            height: rect.height
        )
        container.frame = local

        let shape = CGMutablePath()
        shape.addPath(PanelGeometry.path(
            in: NSRect(origin: .zero, size: local.size),
            style: style
        ))
        mask.path = shape

        if let ownGlass {
            // the same outline in the window's coordinates, fillets and all
            ownGlass.frame = root.bounds
            // one silhouette, so no seam shows where a fillet meets the panel
            let outline = PanelGeometry.path(in: local, style: style).normalized()
            ownMask.frame = ownGlass.bounds
            ownMask.path = outline
            ownTint?.frame = ownGlass.bounds
            ownEffect?.frame = ownGlass.bounds
            ownGlass.alphaValue = glassFade
        }

        if let chrome {
            chrome.frame = NSRect(origin: .zero, size: local.size)
            chrome.fit(size: local.size, style: style)
            chrome.alphaValue = chromeAlpha
            if placement?.attached == true, local.height > 1 {
                // no outline along the edge it hangs from, nor down its sides
                // where the fillets curve into the bar: there it's the bar
                let clear = min(1, (style.filletRadius + 4) / local.height)
                let solid = min(1, (style.filletRadius + 22) / local.height)
                chromeMask.colors = [NSColor.clear.cgColor, NSColor.clear.cgColor,
                                     NSColor.black.cgColor, NSColor.black.cgColor]
                chromeMask.locations = [0, NSNumber(value: Double(clear)), NSNumber(value: Double(solid)), 1]
                // from the edge it hangs from, inward
                chromeMask.startPoint = CGPoint(x: 0.5, y: edge == .top ? 1 : 0)
                chromeMask.endPoint = CGPoint(x: 0.5, y: edge == .top ? 0 : 1)
                chromeMask.frame = NSRect(x: -40, y: 0, width: local.width + 80, height: local.height)
                if chrome.layer?.mask !== chromeMask { chrome.wantsLayer = true; chrome.layer?.mask = chromeMask }
            }
        }

        guard let host else {
            glass?.setResting(rect, style: style)
            glass?.setFade(glassFade)
            return
        }
        if squash {
            // Wobbling (or a CRT collapsing): the content is squished with the
            // outline — laid out at its own size and drawn into the deformed
            // rectangle.
            host.frame = NSRect(origin: .zero, size: local.size)
            host.bounds = NSRect(origin: .zero, size: size)
            host.alphaValue = hostAlpha
        } else {
            // Growing: the content keeps its final size and stays pinned to the
            // anchored edge, so the growing outline reveals it. It is centred
            // along the edge, which is the axis the pill grows about. It also
            // trails the outline a little — drifting in from the edge and
            // fading up — so it reads as carried out by the panel rather than
            // uncovered by it.
            var origin = CGPoint.zero
            switch edge {
            case .bottom: origin = CGPoint(x: (local.width - size.width) / 2, y: -drift)
            case .top: origin = CGPoint(x: (local.width - size.width) / 2, y: local.height - size.height + drift)
            case .leading: origin = CGPoint(x: -drift, y: (local.height - size.height) / 2)
            case .trailing: origin = CGPoint(x: local.width - size.width + drift, y: (local.height - size.height) / 2)
            }
            host.frame = NSRect(origin: origin, size: size)
            host.bounds = NSRect(origin: .zero, size: size)
            host.alphaValue = hostAlpha
        }
        if placement?.attached == true, size.height > 20 {
            let fade = 8 / size.height
            contentMask.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor]
            contentMask.locations = [0, NSNumber(value: Double(fade)), 1]
            contentMask.startPoint = CGPoint(x: 0.5, y: edge == .top ? 1 : 0)
            contentMask.endPoint = CGPoint(x: 0.5, y: edge == .top ? 0 : 1)
            contentMask.frame = NSRect(origin: .zero, size: size)
            if host.layer?.mask !== contentMask { host.wantsLayer = true; host.layer?.mask = contentMask }
        }

        glass?.setResting(rect, style: style)
        glass?.setFade(glassFade)
    }
}
