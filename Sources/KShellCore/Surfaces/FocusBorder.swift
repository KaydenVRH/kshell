import AppKit
import QuartzCore

/// A border round the focused window, in the theme's look (`[window_border]`).
///
/// JankyBorders draws a static line in two colours. This one is the shell's:
/// it glides after focus on a spring when focus moves to another window, and
/// stretches with a window as the tiling changes, and it wears the theme —
/// Arcane's sigils and motes, Eclipse's moonlit line and its sun.
///
/// It is a click-through window at the ordinary level, ordered just above the
/// focused window, so other windows still cover it. Where the focused window
/// is comes from the window server, polled: twenty times a second while
/// something is moving (focus changing, a workspace switch, a drag, the window
/// itself on the move) and four times a second otherwise — asking the window
/// server for every window's description is far from free, and twenty times a
/// second all day it was the shell's busiest work. No Accessibility needed.
final class FocusBorder {
    private let config: WindowBorderConfig
    private let panel: NSPanel
    private let chrome: FocusChrome
    private var poll: Timer?
    private var clock: FrameClock?
    private var tokens: [NSObjectProtocol] = []
    private var mouse: Any?
    /// Polled quickly until then: something has just moved or is moving.
    private var busyUntil = Date.distantPast
    /// What the last poll found, to notice the window moving.
    private var seen: CGRect?
    private static let busyRate: TimeInterval = 1.0 / 20
    private static let restingRate: TimeInterval = 1.0 / 4
    /// The window followed, and where the border is heading (AppKit points).
    private var target: (id: CGWindowID, frame: CGRect)?
    private var x = SpringValue(0), y = SpringValue(0), w = SpringValue(0), h = SpringValue(0)
    private var shown = false
    /// The next placement jumps rather than glides (a workspace switch).
    private var snap = true
    /// Hidden while a workspace switch is animating.
    private var paused = false
    private var lastOrder = Date.distantPast

    /// Room round the line for the glow and the sigils.
    static let margin: CGFloat = 36
    static let spring = Spring(response: 0.26, damping: 0.86)

    init(config: WindowBorderConfig, theme: Theme) {
        self.config = config
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .normal
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let root = NSView()
        root.wantsLayer = true
        panel.contentView = root
        chrome = FocusChromes.make(for: theme, config: config)
        root.addSubview(chrome)

        stopJankyBorders()
        let centre = NSWorkspace.shared.notificationCenter
        tokens.append(centre.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                         queue: .main) { [weak self] _ in self?.wake() })
        tokens.append(EventBus.observe("aerospace_workspace_change") { [weak self] _ in
            self?.snap = true
            self?.wake()
        })
        // AeroSpace's `on-focus-changed`: focus moving between windows of one
        // app, which no app activation announces
        tokens.append(EventBus.observe("window_focus_changed") { [weak self] _ in self?.wake() })
        tokens.append(EventBus.observe("workspace_transition") { [weak self] payload in
            self?.setPaused(payload == "begin")
        })
        // a window being dragged or resized by hand
        mouse = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] _ in
            self?.busy()
        }
        wake()
    }

    /// Something has changed: look now, and keep looking quickly for a while.
    private func wake() {
        busy()
        refresh()
    }

    /// Poll quickly for the next second.
    private func busy() {
        let quick = busyUntil < Date()
        busyUntil = Date().addingTimeInterval(1.2)
        if quick || poll == nil { schedule() }
    }

    /// The next look: soon while something is moving, at rest otherwise.
    private func schedule() {
        poll?.invalidate()
        let interval = busyUntil > Date() ? Self.busyRate : Self.restingRate
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.refresh()
            self.schedule()
        }
        timer.tolerance = interval * 0.2
        RunLoop.main.add(timer, forMode: .common)
        poll = timer
    }

    func stop() {
        poll?.invalidate()
        poll = nil
        if let mouse { NSEvent.removeMonitor(mouse) }
        mouse = nil
        clock?.stop()
        clock = nil
        for token in tokens { NotificationCenter.default.removeObserver(token); NSWorkspace.shared.notificationCenter.removeObserver(token) }
        tokens.removeAll()
        panel.orderOut(nil)
    }

    deinit { stop() }

    /// JankyBorders would draw its own line over this one.
    private func stopJankyBorders() {
        DispatchQueue.global(qos: .utility).async {
            _ = Shell.capture("pkill -x borders", timeout: 2)
        }
    }

    private func setPaused(_ paused: Bool) {
        self.paused = paused
        if paused {
            panel.orderOut(nil)
            shown = false
        } else {
            snap = true
            wake()
        }
    }

    // MARK: following

    /// The frontmost app's frontmost ordinary window, in AppKit points.
    static func focused() -> (id: CGWindowID, frame: CGRect)? {
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              front != ProcessInfo.processInfo.processIdentifier,
              let main = NSScreen.screens.first else { return nil }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? pid_t) == front,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: bounds),
                  cg.width > 80, cg.height > 60 else { continue }
            // Core Graphics counts down from the top of the main display
            return (id, CGRect(x: cg.minX, y: main.frame.height - cg.maxY, width: cg.width, height: cg.height))
        }
        return nil
    }

    private func refresh() {
        guard !paused else { return }
        guard let found = Self.focused(),
              // a full-screen window has no room for a border
              !NSScreen.screens.contains(where: { $0.frame == found.frame }) else {
            hide()
            return
        }
        let changed = target?.id != found.id
        // on the move (or a new window): keep up with it
        if changed || seen != found.frame {
            seen = found.frame
            if busyUntil < Date() { busy() } else { busyUntil = Date().addingTimeInterval(1.2) }
        }
        target = found
        if changed { chrome.arrived() }
        if !shown || snap {
            place(found.frame, jump: true)
        } else {
            head(to: found.frame)
        }
        if changed || Date().timeIntervalSince(lastOrder) > 0.5 {
            lastOrder = Date()
            panel.order(.above, relativeTo: Int(found.id))
        }
        if !shown {
            shown = true
            panel.orderFront(nil)
            panel.order(.above, relativeTo: Int(found.id))
        }
        snap = false
    }

    private func hide() {
        guard shown else { return }
        shown = false
        target = nil
        panel.orderOut(nil)
    }

    private func head(to frame: CGRect) {
        x.target = frame.minX; y.target = frame.minY; w.target = frame.width; h.target = frame.height
        guard abs(x.value - x.target) + abs(y.value - y.target) + abs(w.value - w.target) + abs(h.value - h.target) > 0.5
        else { return }
        if clock == nil, let screen = NSScreen.main {
            clock = FrameClock(screen: screen) { [weak self] dt in self?.step(dt) ?? false }
        }
        clock?.start()
    }

    private func step(_ dt: Double) -> Bool {
        var moving = false
        for keyPath in [\FocusBorder.x, \FocusBorder.y, \FocusBorder.w, \FocusBorder.h] {
            var v = self[keyPath: keyPath]
            v.advance(by: dt, spring: Self.spring)
            if abs(v.value - v.target) < 0.3, abs(v.velocity) < 2 { v.settle() } else { moving = true }
            self[keyPath: keyPath] = v
        }
        layout()
        return moving
    }

    private func place(_ frame: CGRect, jump: Bool) {
        x = SpringValue(frame.minX); y = SpringValue(frame.minY)
        w = SpringValue(frame.width); h = SpringValue(frame.height)
        clock?.stop()
        layout()
    }

    private func layout() {
        let window = CGRect(x: x.value, y: y.value, width: w.value, height: h.value)
        let m = Self.margin + CGFloat(config.gap)
        let outer = window.insetBy(dx: -m, dy: -m)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrame(outer, display: false)
        chrome.frame = CGRect(origin: .zero, size: outer.size)
        let ring = CGRect(origin: .zero, size: outer.size).insetBy(dx: Self.margin, dy: Self.margin)
        chrome.fit(ring: ring, radius: CGFloat(config.radius + config.gap))
        CATransaction.commit()
    }
}

/// What a theme draws round the focused window.
class FocusChrome: NSView {
    let config: WindowBorderConfig
    init(config: WindowBorderConfig) {
        self.config = config
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Lay out round `ring` (the line's rectangle, in this view) with corners
    /// of `radius`. Called every frame the border moves.
    func fit(ring: CGRect, radius: CGFloat) {}
    /// Focus has just landed on a new window.
    func arrived() {}

    var glow: Float { Float(config.glow) }
    var width: CGFloat { CGFloat(config.width) }

    static func outline(_ ring: CGRect, _ radius: CGFloat) -> CGPath {
        let r = min(radius, min(ring.width, ring.height) / 2)
        return CGPath(roundedRect: ring, cornerWidth: r, cornerHeight: r, transform: nil)
    }
}

enum FocusChromes {
    static func make(for theme: Theme, config: WindowBorderConfig) -> FocusChrome {
        if Arcane.isArcane(theme) { return ArcaneFocusChrome(config: config) }
        if Eclipse.isEclipse(theme) { return EclipseFocusChrome(config: config) }
        if Tempest.isTempest(theme) { return TempestFocusChrome(config: config) }
        if Obsidian.isObsidian(theme) { return ObsidianFocusChrome(config: config) }
        if Solitude.isSolitude(theme) { return SolitudeFocusChrome(config: config) }
        if Neon.isNeon(theme) { return NeonFocusChrome(config: config) }
        if Dusk.isDusk(theme) { return DuskFocusChrome(config: config) }
        if Astral.isAstral(theme) { return AstralFocusChrome(config: config) }
        if Calm.isCalm(theme) { return CalmFocusChrome(config: config, theme: theme) }
        return PlainFocusChrome(config: config, theme: theme)
    }
}

/// Any other theme: its accent running into its highlight, glowing.
final class PlainFocusChrome: FocusChrome {
    private let halo = CAShapeLayer()
    private let line = CAGradientLayer()
    private let lineMask = CAShapeLayer()

    init(config: WindowBorderConfig, theme: Theme) {
        super.init(config: config)
        let accent = theme.accent?.nsColor ?? .controlAccentColor
        let highlight = theme.highlight?.nsColor ?? accent
        halo.fillColor = nil
        halo.strokeColor = accent.withAlphaComponent(0.5).cgColor
        halo.shadowColor = accent.cgColor
        halo.shadowRadius = 10
        halo.shadowOpacity = 0.9 * min(glow, 1)
        halo.shadowOffset = .zero
        layer?.addSublayer(halo)
        line.colors = [accent.cgColor, highlight.cgColor]
        line.startPoint = CGPoint(x: 0, y: 1)
        line.endPoint = CGPoint(x: 1, y: 0)
        lineMask.fillColor = nil
        lineMask.strokeColor = NSColor.black.cgColor
        line.mask = lineMask
        layer?.addSublayer(line)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func fit(ring: CGRect, radius: CGFloat) {
        let path = Self.outline(ring, radius)
        halo.frame = bounds
        halo.path = path
        halo.lineWidth = width
        halo.bakeGlow(shape: path, width: width)
        line.frame = bounds
        lineMask.frame = bounds
        lineMask.path = path
        lineMask.lineWidth = width
    }
}

// MARK: - Calm (Paper, Moss)

/// The calm themes: a soft hairline round the window, its two colours meeting
/// along it — the accent at the top leading corner warming into the highlight
/// and fading toward the foot, the way the menus' rims do — with a low glow
/// that stays out of the way. On the top leading corner, the frame's mark: a
/// brighter stroke down the side and along the top. Focus landing on a window
/// draws the mark out from the corner and lifts the glow for a moment;
/// otherwise nothing moves.
final class CalmFocusChrome: FocusChrome {
    private let edge = CAShapeLayer()
    private let halo = CAShapeLayer()
    private let flare = CAShapeLayer()
    private let line = CAGradientLayer()
    private let lineMask = CAShapeLayer()
    private let mark = CAGradientLayer()
    private let markMask = CAShapeLayer()
    /// Where the corner sits along the mark's path, 0…1: it draws out from here.
    private var cornerAt: CGFloat = 0.3
    private let light: Bool
    /// A soft light gliding once round the outline every drift, just after
    /// the bar's: a wide faint wash with a brighter core.
    private let wash = CAShapeLayer()
    private let runner = CAShapeLayer()
    private var recurring: [Recurring] = []

    init(config: WindowBorderConfig, theme: Theme) {
        let accent = theme.accent?.nsColor ?? Calm.accent
        let glowColour = theme.highlight?.nsColor ?? Calm.glow
        let ground = (theme.background?.nsColor ?? Calm.ground).usingColorSpace(.sRGB) ?? Calm.ground
        light = 0.2126 * ground.redComponent + 0.7152 * ground.greenComponent + 0.0722 * ground.blueComponent > 0.55
        super.init(config: config)

        // the whole outline, faint, so the foot still reads where the colour fades
        edge.fillColor = nil
        edge.strokeColor = accent.withAlphaComponent(light ? 0.3 : 0.18).cgColor
        layer?.addSublayer(edge)

        // a low, baked glow: present, never loud
        halo.fillColor = nil
        halo.strokeColor = nil
        halo.shadowColor = accent.cgColor
        halo.shadowRadius = 3 + 3 * CGFloat(min(glow, 2))
        halo.shadowOpacity = (light ? 0.2 : 0.32) * min(1.5, glow)
        halo.shadowOffset = .zero
        layer?.addSublayer(halo)

        // the lift as focus lands: a wider glow in the highlight, faded out
        flare.fillColor = nil
        flare.strokeColor = nil
        flare.shadowColor = glowColour.cgColor
        flare.shadowRadius = halo.shadowRadius * 2
        flare.shadowOpacity = (light ? 0.45 : 0.7) * min(1, glow)
        flare.shadowOffset = .zero
        flare.opacity = 0
        layer?.addSublayer(flare)

        line.colors = [accent.withAlphaComponent(0.85).cgColor, glowColour.withAlphaComponent(0.6).cgColor,
                       accent.withAlphaComponent(light ? 0.3 : 0.2).cgColor]
        line.locations = [0, 0.4, 1]
        line.startPoint = CGPoint(x: 0, y: 1)
        line.endPoint = CGPoint(x: 0.85, y: 0)
        lineMask.fillColor = nil
        lineMask.strokeColor = NSColor.black.cgColor
        lineMask.lineCap = .round
        line.mask = lineMask
        layer?.addSublayer(line)

        mark.colors = [accent.withAlphaComponent(0).cgColor, accent.cgColor, glowColour.cgColor,
                       glowColour.withAlphaComponent(0).cgColor]
        mark.locations = [0, 0.3, 0.6, 1]
        mark.startPoint = CGPoint(x: 0, y: 0)
        mark.endPoint = CGPoint(x: 1, y: 0.75)
        markMask.fillColor = nil
        markMask.strokeColor = NSColor.black.cgColor
        markMask.lineCap = .round
        markMask.lineJoin = .round
        mark.mask = markMask
        layer?.addSublayer(mark)

        for (shape, colour) in [(wash, accent), (runner, glowColour)] {
            shape.fillColor = nil
            shape.strokeColor = colour.cgColor
            shape.lineCap = .round
            shape.lineJoin = .round
            shape.strokeStart = 0
            shape.strokeEnd = 0
            shape.opacity = 0
            layer?.addSublayer(shape)
        }
        let period = Calm.driftPeriod
        recurring = [Recurring(every: period, after: Recurring.untilNext(period) + 0.9) { [weak self] in self?.glide() }]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func fit(ring: CGRect, radius: CGFloat) {
        let path = Self.outline(ring, radius)
        let hairline = max(1, width * 0.75)
        edge.frame = bounds
        edge.path = path
        edge.lineWidth = hairline
        halo.frame = bounds
        halo.bakeGlow(shape: path, width: width)
        flare.frame = bounds
        flare.bakeGlow(shape: path, width: width)
        line.frame = bounds
        lineMask.frame = bounds
        lineMask.path = path
        lineMask.lineWidth = width

        // the mark: down the side and along the top, round the corner's curve
        let r = min(radius, min(ring.width, ring.height) / 2)
        let arm = max(0, min(80, ring.height / 4 - r, ring.width / 6))
        let corner = CGPoint(x: ring.minX, y: ring.maxY)
        let stroke = CGMutablePath()
        stroke.move(to: CGPoint(x: corner.x, y: corner.y - r - arm))
        stroke.addLine(to: CGPoint(x: corner.x, y: corner.y - r))
        if r > 0 {
            stroke.addArc(tangent1End: corner, tangent2End: CGPoint(x: corner.x + r, y: corner.y), radius: r)
        }
        stroke.addLine(to: CGPoint(x: corner.x + r + arm * 2, y: corner.y))
        let total = arm * 3 + .pi * r / 2
        cornerAt = total > 0 ? (arm + .pi * r / 4) / total : 0.3
        let pad = width + 2
        let box = CGRect(x: corner.x - pad, y: corner.y - r - arm - pad, width: r + arm * 2 + pad * 2,
                         height: r + arm + pad * 2)
        mark.frame = box
        markMask.frame = CGRect(origin: .zero, size: box.size)
        markMask.path = stroke.copy(using: [CGAffineTransform(translationX: -box.minX, y: -box.minY)])
        markMask.lineWidth = width + 0.75

        // starting from the top leading corner, where the mark is, clockwise
        let fromCorner = CGMutablePath()
        fromCorner.move(to: CGPoint(x: ring.minX + r, y: ring.maxY))
        fromCorner.addArc(tangent1End: CGPoint(x: ring.maxX, y: ring.maxY), tangent2End: CGPoint(x: ring.maxX, y: ring.minY), radius: r)
        fromCorner.addArc(tangent1End: CGPoint(x: ring.maxX, y: ring.minY), tangent2End: CGPoint(x: ring.minX, y: ring.minY), radius: r)
        fromCorner.addArc(tangent1End: CGPoint(x: ring.minX, y: ring.minY), tangent2End: CGPoint(x: ring.minX, y: ring.maxY), radius: r)
        fromCorner.addArc(tangent1End: CGPoint(x: ring.minX, y: ring.maxY), tangent2End: CGPoint(x: ring.maxX, y: ring.maxY), radius: r)
        fromCorner.closeSubpath()
        for shape in [wash, runner] {
            shape.frame = bounds
            shape.path = fromCorner
        }
        wash.lineWidth = width + 3
        runner.lineWidth = width + 0.5
    }

    /// The light gliding once round, slowly, fading in and out.
    private func glide() {
        guard !Motion.reduced, bounds.width > 60 else { return }
        let duration = 4.2
        let ease = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.35, 1)
        for (shape, length, peak) in [(wash, CGFloat(0.14), Float(light ? 0.18 : 0.22)),
                                      (runner, CGFloat(0.07), Float(light ? 0.7 : 0.85))] {
            let start = CAKeyframeAnimation(keyPath: "strokeStart")
            start.values = [0, 1 - length]
            let end = CAKeyframeAnimation(keyPath: "strokeEnd")
            end.values = [length, 1]
            let show = CAKeyframeAnimation(keyPath: "opacity")
            show.values = [0, peak, peak, 0]
            show.keyTimes = [0, 0.15, 0.75, 1]
            let group = CAAnimationGroup()
            group.animations = [start, end, show]
            group.duration = duration
            group.timingFunction = ease
            group.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            shape.add(group, forKey: "glide")
        }
    }

    override func arrived() {
        guard !Motion.reduced else { return }
        let ease = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        let start = CABasicAnimation(keyPath: "strokeStart")
        start.fromValue = cornerAt
        start.toValue = 0
        let end = CABasicAnimation(keyPath: "strokeEnd")
        end.fromValue = cornerAt
        end.toValue = 1
        let draw = CAAnimationGroup()
        draw.animations = [start, end]
        draw.duration = 0.24
        draw.timingFunction = ease
        markMask.add(draw, forKey: "draw")

        let lift = CAKeyframeAnimation(keyPath: "opacity")
        lift.values = [0, 1, 0]
        lift.keyTimes = [0, 0.2, 1]
        lift.duration = 0.45
        flare.add(lift, forKey: "lift")
    }
}

// MARK: - Arcane

/// Arcane: a violet line running into rose, breathing; a heptagram turning at
/// each corner, the two diagonals against each other; motes rising off the
/// window's foot; a spark running round now and then. Focus landing on a
/// window throws sparks off its outline and flares the line.
///
/// The border is on screen all the time, and its layers are the size of the
/// window — often the whole display — so nothing here may move every frame
/// for good: the breath and the sigils run at an ambient frame rate, and the
/// colours' drift, the motes and the spark come in the shared gusts.
final class ArcaneFocusChrome: FocusChrome {
    private let halo = CAShapeLayer()
    /// A wider glow, baked once, that flashes as focus lands: animating the
    /// halo's own shadow radius re-blurred the whole outline every frame.
    private let flare = CAShapeLayer()
    private let line = CAGradientLayer()
    private let lineMask = CAShapeLayer()
    private let runner = CAShapeLayer()
    /// The outline glowing spectral while the spark runs. Its own baked layer,
    /// so the moving spark isn't re-rasterised with a window-sized shadow.
    private let runnerGlow = CAShapeLayer()
    private var sigils: [CAShapeLayer] = []
    private let motes = CAEmitterLayer()
    private let burst = CAEmitterLayer()
    private var recurring: [Recurring] = []

    override init(config: WindowBorderConfig) {
        super.init(config: config)
        halo.fillColor = nil
        halo.strokeColor = Arcane.violet.withAlphaComponent(0.6).cgColor
        halo.shadowColor = Arcane.violet.cgColor
        halo.shadowRadius = 9 + 7 * CGFloat(glow)
        halo.shadowOpacity = min(1, glow)
        halo.shadowOffset = .zero
        halo.add(breathing(from: 0.5, period: 2.6).slowAmbient(), forKey: "breathe")
        layer?.addSublayer(halo)

        flare.fillColor = nil
        flare.strokeColor = nil
        flare.shadowColor = Arcane.violet.cgColor
        flare.shadowRadius = halo.shadowRadius * 2.2
        flare.shadowOpacity = min(1, glow)
        flare.shadowOffset = .zero
        flare.opacity = 0
        layer?.addSublayer(flare)

        line.colors = [Arcane.violet.cgColor, Arcane.rose.cgColor, Arcane.violet.cgColor]
        line.locations = [0, 0.5, 1]
        line.startPoint = CGPoint(x: 0, y: 1)
        line.endPoint = CGPoint(x: 1, y: 0)
        lineMask.fillColor = nil
        lineMask.strokeColor = NSColor.black.cgColor
        line.mask = lineMask
        layer?.addSublayer(line)

        motes.emitterShape = .line
        motes.renderMode = .additive
        motes.emitterCells = Arcane.cells(rate: 1.4, velocity: 18, lifetime: 3.4, scale: 0.22)
        layer?.addSublayer(motes)

        for index in 0..<4 {
            let sigil = CAShapeLayer()
            sigil.fillColor = nil
            sigil.strokeColor = (index % 2 == 0 ? Arcane.rose : Arcane.violet).withAlphaComponent(0.9).cgColor
            sigil.lineWidth = 0.9
            sigil.shadowColor = Arcane.violet.cgColor
            sigil.shadowRadius = 5
            sigil.shadowOpacity = min(1, glow)
            sigil.shadowOffset = .zero
            sigil.path = Self.heptagram(radius: 8)
            sigil.bounds = CGRect(x: -10, y: -10, width: 20, height: 20)
            sigil.bakeGlow(shape: sigil.path, width: 0.9)
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = (index == 0 || index == 3 ? 1 : -1) * CGFloat.pi * 2
            turn.duration = 14
            turn.repeatCount = .infinity
            sigil.add(turn.ambient(), forKey: "turn")
            sigils.append(sigil)
            layer?.addSublayer(sigil)
        }

        runnerGlow.fillColor = nil
        runnerGlow.strokeColor = nil
        runnerGlow.shadowColor = Arcane.spark.cgColor
        runnerGlow.shadowRadius = 8
        runnerGlow.shadowOpacity = 1
        runnerGlow.shadowOffset = .zero
        runnerGlow.opacity = 0
        layer?.addSublayer(runnerGlow)

        runner.fillColor = nil
        runner.strokeColor = NSColor.white.cgColor
        runner.lineCap = .round
        runner.strokeStart = 0
        runner.strokeEnd = 0
        runner.opacity = 0
        layer?.addSublayer(runner)

        burst.emitterShape = .rectangle
        burst.emitterMode = .outline
        burst.renderMode = .additive
        burst.birthRate = 0
        let cells = Arcane.cells(rate: 26, velocity: 55, lifetime: 0.9, scale: 0.3)
        for cell in cells { cell.emissionRange = .pi * 2; cell.yAcceleration = 20 }
        burst.emitterCells = cells
        layer?.addSublayer(burst)

        // In step with the bar's and the menus' gusts, so every display rests
        // between them.
        let period = Arcane.gustPeriod
        recurring = [
            motes.gusting(every: period, for: 3.5),
            Recurring(every: period, after: Recurring.untilNext(period)) { [weak self] in self?.drift() },
            Recurring(every: period / 2, after: Recurring.untilNext(period / 2) + 0.6) { [weak self] in self?.run() },
        ]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// A star of seven points, each joined to the third along.
    static func heptagram(radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        var index = 0
        for step in 0...7 {
            let angle = CGFloat(index) / 7 * 2 * .pi + .pi / 2
            let point = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            index = (index + 3) % 7
        }
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: -radius * 1.15, y: -radius * 1.15, width: radius * 2.3, height: radius * 2.3))
        return path
    }

    override func fit(ring: CGRect, radius: CGFloat) {
        let path = Self.outline(ring, radius)
        halo.frame = bounds
        halo.path = path
        halo.lineWidth = width
        halo.bakeGlow(shape: path, width: width)
        flare.frame = bounds
        flare.bakeGlow(shape: path, width: width)
        line.frame = bounds
        lineMask.frame = bounds
        lineMask.path = path
        lineMask.lineWidth = width
        runnerGlow.frame = bounds
        runnerGlow.bakeGlow(shape: path, width: width)
        runner.frame = bounds
        runner.path = path
        runner.lineWidth = width + 1.2
        // the sigils sit on the corners' curves
        let inset = min(radius, min(ring.width, ring.height) / 2) * 0.29
        let corners = [CGPoint(x: ring.minX + inset, y: ring.maxY - inset), CGPoint(x: ring.maxX - inset, y: ring.maxY - inset),
                       CGPoint(x: ring.minX + inset, y: ring.minY + inset), CGPoint(x: ring.maxX - inset, y: ring.minY + inset)]
        for (sigil, corner) in zip(sigils, corners) { sigil.position = corner }
        motes.frame = bounds
        motes.emitterPosition = CGPoint(x: ring.midX, y: ring.minY)
        motes.emitterSize = CGSize(width: ring.width * 0.9, height: 1)
        burst.frame = bounds
        burst.emitterPosition = CGPoint(x: ring.midX, y: ring.midY)
        burst.emitterSize = ring.size
    }

    override func arrived() {
        Arcane.burst(burst, strength: 1, for: 0.22)
        let flash = CABasicAnimation(keyPath: "opacity")
        flash.fromValue = 1
        flash.toValue = 0
        flash.duration = 0.6
        flash.timingFunction = CAMediaTimingFunction(name: .easeOut)
        flare.add(flash, forKey: "flare")
        run()
    }

    /// The colours drift round the outline and back, once a gust.
    private func drift() {
        let drift = CABasicAnimation(keyPath: "locations")
        drift.fromValue = [0, 0.5, 1]
        drift.toValue = [0, 0.15, 1]
        drift.duration = 3.5
        drift.autoreverses = true
        drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        line.add(drift.ambient(), forKey: "drift")
    }

    /// A spark racing once round the outline.
    private func run() {
        let length: CGFloat = 0.06
        let start = CAKeyframeAnimation(keyPath: "strokeStart")
        start.values = [0, 1 - length]
        let end = CAKeyframeAnimation(keyPath: "strokeEnd")
        end.values = [length, 1]
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, 1, 1, 0]
        show.keyTimes = [0, 0.08, 0.85, 1]
        let group = CAAnimationGroup()
        group.animations = [start, end, show]
        group.duration = 1.4
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.3, 1)
        // fast enough to want more than the ambient rate, not the full 120
        group.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        runner.add(group, forKey: "run")
        let glow = show.copy() as! CAKeyframeAnimation
        glow.duration = group.duration
        glow.timingFunction = group.timingFunction
        glow.preferredFrameRateRange = group.preferredFrameRateRange
        runnerGlow.add(glow, forKey: "run")
    }
}

// MARK: - Tempest

/// Tempest: a charged blue line round the window, humming, with an electrode
/// at each corner. Focus landing on a window flares it and the whole outline
/// bursts into live current — a jagged white-hot line twitching round it,
/// arcs leaping off the edge with a spit of sparks — which crackles a moment
/// and dies back down. The storm stirs it again on every gust.
///
/// The current is drawn for one size of window, a dozen shapes deep, so it
/// is only redrawn once the border has settled; while the border is still
/// moving, a surge waits for it.
final class TempestFocusChrome: FocusChrome {
    private let halo = CAShapeLayer()
    /// A wider glow, baked once, that flashes as focus lands.
    private let flare = CAShapeLayer()
    private let line = CAShapeLayer()
    private let current: ElectricRim
    private let leapGlow: CAShapeLayer
    private let leapCore: CAShapeLayer
    private let sparks = CAEmitterLayer()
    private var nodes: [CALayer] = []
    private var recurring: [Recurring] = []
    private var ring: CGRect = .zero
    private var radius: CGFloat = 0
    private var settling: DispatchWorkItem?
    /// How long the current is to crackle once the border settles.
    private var pending: TimeInterval?
    private var surges = 0

    override init(config: WindowBorderConfig) {
        current = ElectricRim(amplitude: 2.4, core: max(1, CGFloat(config.width) * 0.8))
        let bolt = Tempest.boltLayers(in: .zero, glow: 7, core: 1.3)
        leapGlow = bolt.glow
        leapCore = bolt.core
        super.init(config: config)

        halo.fillColor = nil
        halo.strokeColor = Tempest.volt.withAlphaComponent(0.55).cgColor
        halo.shadowColor = Tempest.volt.cgColor
        halo.shadowRadius = 8 + 6 * CGFloat(glow)
        halo.shadowOpacity = min(1, glow)
        halo.shadowOffset = .zero
        halo.add(breathing(from: 0.55, period: 3.1).slowAmbient(), forKey: "breathe")
        layer?.addSublayer(halo)

        flare.fillColor = nil
        flare.strokeColor = nil
        flare.shadowColor = Tempest.flash.cgColor
        flare.shadowRadius = halo.shadowRadius * 2.2
        flare.shadowOpacity = min(1, glow)
        flare.shadowOffset = .zero
        flare.opacity = 0
        layer?.addSublayer(flare)

        line.fillColor = nil
        line.strokeColor = Tempest.volt.blended(withFraction: 0.35, of: Tempest.flash)?.cgColor ?? Tempest.volt.cgColor
        layer?.addSublayer(line)

        layer?.addSublayer(current.layer)

        for index in 0..<4 {
            let node = CALayer()
            node.contents = Tempest.node
            node.bounds = CGRect(x: 0, y: 0, width: 14, height: 14)
            node.compositingFilter = "screenBlendMode"
            node.opacity = 0.45
            node.add(breathing(from: 0.25, period: 2.3 + Double(index) * 0.4).slowAmbient(), forKey: "breathe")
            nodes.append(node)
            layer?.addSublayer(node)
        }

        layer?.addSublayer(leapGlow)
        layer?.addSublayer(leapCore)
        sparks.emitterShape = .point
        sparks.renderMode = .additive
        sparks.birthRate = 0
        sparks.emitterCells = Tempest.crackle(rate: 220, velocity: 95, lifetime: 0.4, scale: 0.28)
        layer?.addSublayer(sparks)

        // In step with the frame's and the bar's gusts, a beat behind them.
        let period = Tempest.gustPeriod
        recurring = [
            Recurring(every: period, after: Recurring.untilNext(period) + 1.1) { [weak self] in self?.charge(for: 2.2) },
        ]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func fit(ring: CGRect, radius: CGFloat) {
        let path = Self.outline(ring, radius)
        halo.frame = bounds
        halo.path = path
        halo.lineWidth = width
        halo.bakeGlow(shape: path, width: width)
        flare.frame = bounds
        flare.bakeGlow(shape: path, width: width)
        line.frame = bounds
        line.path = path
        line.lineWidth = width
        for shape in [leapGlow, leapCore] { shape.frame = bounds }
        sparks.frame = bounds
        // the electrodes sit on the corners' curves
        let inset = min(radius, min(ring.width, ring.height) / 2) * 0.29
        let corners = [CGPoint(x: ring.minX + inset, y: ring.maxY - inset), CGPoint(x: ring.maxX - inset, y: ring.maxY - inset),
                       CGPoint(x: ring.minX + inset, y: ring.minY + inset), CGPoint(x: ring.maxX - inset, y: ring.minY + inset)]
        for (node, corner) in zip(nodes, corners) { node.position = corner }

        guard ring != self.ring || radius != self.radius else { return }
        self.ring = ring
        self.radius = radius
        // the current's shapes belong to the old size: put it out until the
        // border settles, then redraw it and let any waiting surge go
        if current.live {
            surges += 1
            current.stop()
            pending = max(pending ?? 0, 0.8)
        }
        settle()
    }

    override func arrived() {
        let flash = CABasicAnimation(keyPath: "opacity")
        flash.fromValue = 1
        flash.toValue = 0
        flash.duration = 0.5
        flash.timingFunction = CAMediaTimingFunction(name: .easeOut)
        flare.add(flash, forKey: "flare")
        charge(for: 1.3)
    }

    private func settle() {
        settling?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settled() }
        settling = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func settled() {
        settling = nil
        guard ring.width > 4, ring.height > 4 else { return }
        current.fit(path: Self.outline(ring, radius), bounds: bounds, seed: Int(ring.width) &* 7 &+ Int(ring.height))
        if let pending {
            self.pending = nil
            surge(for: pending)
        }
    }

    /// Current round the outline for `duration`, once the border is still.
    private func charge(for duration: TimeInterval) {
        guard !Motion.reduced else { return }
        pending = max(pending ?? 0, duration)
        if settling == nil { settled() }
    }

    private func surge(for duration: TimeInterval) {
        surges += 1
        let surge = surges
        current.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self, self.surges == surge else { return }
            self.current.stop(fade: 0.45)
        }
        for (i, node) in nodes.enumerated() {
            let levels: [Float] = [[1, 0.5, 1, 1, 0.2, 0.9, 1], [0.8, 1, 0.3, 1, 1, 0.6], [1, 1, 0.4, 0.8, 1, 0.1, 1, 0.7]][i % 3]
            let stutter = Tempest.stutter(levels, duration: 0.6 + Double(i) * 0.13)
            stutter.repeatCount = Float(duration / stutter.duration)
            node.add(stutter, forKey: "stutter")
        }
        // arcs leap off the edge, one more for a longer surge
        let arcs = duration > 2 ? 3 : 2
        for k in 0..<arcs {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 + Double(k) * duration / Double(arcs + 1)) { [weak self] in
                guard let self, self.surges == surge else { return }
                self.leap(seed: surge &* 13 &+ k &+ Int(self.ring.width))
            }
        }
    }

    private func leap(seed: Int) {
        guard let arc = Tempest.leap(current.points, seed: seed) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        leapGlow.path = arc.path
        leapCore.path = arc.path
        sparks.emitterPosition = arc.ends.1
        CATransaction.commit()
        let flicker = CAKeyframeAnimation(keyPath: "opacity")
        flicker.values = [0, 1, 0.2, 1, 0.4, 0]
        flicker.keyTimes = [0, 0.1, 0.25, 0.4, 0.6, 1]
        flicker.duration = 0.4
        flicker.calculationMode = .discrete
        leapGlow.add(flicker, forKey: "flicker")
        leapCore.add(flicker, forKey: "flicker")
        Arcane.burst(sparks, strength: 1, for: 0.06)
    }
}

// MARK: - Neon

/// Neon: the menus' doubled outline — a magenta tube, and a cyan one a couple
/// of points off it like a misregistered tape — with a chamfered sign tube
/// bracketing the top leading and bottom trailing corners. Focus landing on a
/// window strikes the tubes up with a stutter while the two colours jolt apart
/// and snap back into register. Now and then the brackets flicker like a
/// failing sign, and a bad patch of tape tears a band of the outline sideways.
///
/// The tubes are the size of the window, so they are baked and only ever play
/// one-shots; everything recurring is on the small layers.
final class NeonFocusChrome: FocusChrome {
    private let tubeA = CAShapeLayer()
    private let tubeB = CAShapeLayer()
    /// Top leading and bottom trailing.
    private let brackets = [CAShapeLayer(), CAShapeLayer()]
    /// Two tears, each a band across both sides.
    private var tears: [CALayer] = []
    private var recurring: [Recurring] = []
    private var ring: CGRect = .zero
    private var radius: CGFloat = 0
    private var moved = Date.distantPast
    private var torn = 0

    /// Where the cyan tube sits off the magenta one.
    static let register = CGSize(width: 2, height: -1.5)
    static let arm: CGFloat = 30
    static let chamfer: CGFloat = 11

    override init(config: WindowBorderConfig) {
        super.init(config: config)
        let glowRadius = 5 + 3 * CGFloat(glow)
        for (tube, colour, alpha) in [(tubeB, Neon.cyan, 0.6), (tubeA, Neon.magenta, 0.92)] {
            tube.fillColor = nil
            tube.strokeColor = colour.withAlphaComponent(alpha).cgColor
            tube.shadowColor = colour.cgColor
            tube.shadowRadius = glowRadius
            tube.shadowOpacity = min(1, glow)
            tube.shadowOffset = .zero
            layer?.addSublayer(tube)
        }

        // One corner's tube, arms running right and down from the corner; the
        // other corner is the same shape turned round.
        let box = Self.arm + 12
        let shape = CGMutablePath()
        shape.move(to: CGPoint(x: 6 + Self.arm, y: box - 6))
        shape.addLine(to: CGPoint(x: 6 + Self.chamfer, y: box - 6))
        shape.addLine(to: CGPoint(x: 6, y: box - 6 - Self.chamfer))
        shape.addLine(to: CGPoint(x: 6, y: box - 6 - Self.arm))
        for (index, bracket) in brackets.enumerated() {
            let colour = index == 0 ? Neon.yellow : Neon.cyan
            bracket.bounds = CGRect(x: 0, y: 0, width: box, height: box)
            bracket.anchorPoint = CGPoint(x: 6 / box, y: (box - 6) / box)
            bracket.path = shape
            bracket.fillColor = nil
            bracket.strokeColor = colour.cgColor
            bracket.lineWidth = 2
            bracket.lineCap = .round
            bracket.lineJoin = .round
            bracket.shadowColor = colour.cgColor
            bracket.shadowRadius = 5
            bracket.shadowOpacity = 1
            bracket.shadowOffset = .zero
            if index == 1 { bracket.setAffineTransform(CGAffineTransform(rotationAngle: .pi)) }
            bracket.bakeGlow(shape: shape, width: 2)
            layer?.addSublayer(bracket)

            let flicker = CAKeyframeAnimation(keyPath: "opacity")
            flicker.values = [1, 1, 0.15, 1, 0.35, 0.9, 1, 1]
            flicker.keyTimes = [0, 0.84, 0.845, 0.86, 0.87, 0.885, 0.9, 1]
            flicker.duration = 6.1 + Double(index) * 2.3
            recurring.append(Recurring(replaying: flicker, on: bracket, forKey: "flicker"))
        }

        for index in 0..<4 {
            let tear = CALayer()
            tear.backgroundColor = (index % 2 == 0 ? Neon.magenta : Neon.cyan).withAlphaComponent(0.85).cgColor
            tear.shadowColor = tear.backgroundColor
            tear.shadowRadius = 3
            tear.shadowOpacity = 1
            tear.shadowOffset = .zero
            tear.opacity = 0
            tears.append(tear)
            layer?.addSublayer(tear)
        }
        recurring.append(Recurring(every: 8.7, after: 3.4) { [weak self] in self?.tear() })
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func fit(ring: CGRect, radius: CGFloat) {
        let path = Self.outline(ring, radius)
        for tube in [tubeA, tubeB] {
            tube.path = path
            tube.lineWidth = width
            tube.bakeGlow(shape: path, width: width)
        }
        tubeA.frame = bounds
        tubeB.frame = bounds.offsetBy(dx: Self.register.width, dy: Self.register.height)
        // just outside the line, the chamfer across the window's rounded corner
        let out: CGFloat = 4 + width / 2
        brackets[0].position = CGPoint(x: ring.minX - out, y: ring.maxY + out)
        brackets[1].position = CGPoint(x: ring.maxX + out, y: ring.minY - out)
        let small = ring.width < Self.arm * 3 || ring.height < Self.arm * 3
        for bracket in brackets { bracket.isHidden = small }

        if ring != self.ring || radius != self.radius { moved = Date() }
        self.ring = ring
        self.radius = radius
    }

    override func arrived() {
        guard !Motion.reduced else { return }
        Neon.strike(tubeA)
        Neon.strike(tubeB, delay: 0.05)
        for (index, bracket) in brackets.enumerated() { Neon.strike(bracket, delay: 0.12 + Double(index) * 0.08) }

        // the colours jolt out of register and snap back
        for (tube, sign) in [(tubeA, CGFloat(-1)), (tubeB, CGFloat(1))] {
            let split = CAKeyframeAnimation(keyPath: "transform.translation")
            split.values = [CGSize(width: 6, height: -3), CGSize(width: -3, height: 1.5), CGSize(width: 4, height: -2),
                            CGSize(width: 1, height: 0), .zero]
                .map { NSValue(size: NSSize(width: $0.width * sign, height: $0.height * sign)) }
            split.keyTimes = [0, 0.25, 0.45, 0.7, 1]
            split.duration = 0.34
            split.calculationMode = .discrete
            tube.add(split, forKey: "split")
        }
        tear(strength: 1.4)
    }

    /// A band of the outline torn sideways across both sides for a moment, the
    /// way a bad patch of tape shifts a few lines of the picture.
    private func tear(strength: CGFloat = 1) {
        // not while the border is gliding: the tear would be left behind
        guard !Motion.reduced, Date().timeIntervalSince(moved) > 0.3,
              ring.width > 120, ring.height > 120 else { return }
        torn += 1
        var dice = Tempest.Dice(torn &* 31 &+ Int(ring.height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for band in 0..<2 {
            let height = (6 + 14 * dice.next()) * strength
            let y = ring.minY + radius + dice.next() * max(0, ring.height - 2 * radius - height)
            let shift = (dice.next() < 0.5 ? -1 : 1) * (5 + 7 * dice.next()) * strength
            for (side, x) in [ring.minX, ring.maxX].enumerated() {
                let tear = tears[band * 2 + side]
                tear.frame = CGRect(x: x - width / 2, y: y, width: max(width, 1.5), height: height)
                let flash = CAKeyframeAnimation(keyPath: "opacity")
                flash.values = [0, 1, 0, 0.8, 0]
                flash.keyTimes = [0, 0.15, 0.45, 0.6, 1]
                flash.duration = 0.26
                flash.beginTime = CACurrentMediaTime() + Double(band) * 0.07
                tear.add(flash, forKey: "flash")
                let slide = CAKeyframeAnimation(keyPath: "transform.translation.x")
                slide.values = [shift, -shift * 0.4, shift * 0.6]
                slide.duration = flash.duration
                slide.beginTime = flash.beginTime
                slide.calculationMode = .discrete
                tear.add(slide, forKey: "slide")
            }
        }
        CATransaction.commit()
    }
}

// MARK: - Obsidian

/// Obsidian: a hairline of black glass round the window, faintly lit in its
/// sheen, cold white along the top where the light falls on it. Focus landing
/// on a window sends a glint the whole way round from the top leading corner,
/// a star at its head; after that, when the light comes round (a beat behind
/// the frame's and the bar's), a glint slides along a stretch of it.
///
/// The glint follows one size of window, so it is only refitted once the
/// border has settled; while the border is still moving, a glint waits for it.
final class ObsidianFocusChrome: FocusChrome {
    private let halo = CAShapeLayer()
    private let line = CAGradientLayer()
    private let lineMask = CAShapeLayer()
    private let glint = GlintRunner(width: 1.4, star: 28)
    private var recurring: [Recurring] = []
    private var ring: CGRect = .zero
    private var radius: CGFloat = 0
    private var settling: DispatchWorkItem?
    /// A glint waiting for the border to settle: whole lap or not.
    private var pending: Bool?
    private var passes = 0

    override init(config: WindowBorderConfig) {
        super.init(config: config)

        halo.fillColor = nil
        halo.strokeColor = Obsidian.sheen.withAlphaComponent(0.3).cgColor
        halo.shadowColor = Obsidian.sheen.cgColor
        halo.shadowRadius = 6 + 5 * CGFloat(glow)
        halo.shadowOpacity = min(1, glow) * 0.7
        halo.shadowOffset = .zero
        layer?.addSublayer(halo)

        line.colors = [Obsidian.glint.withAlphaComponent(0.85).cgColor, Obsidian.sheen.withAlphaComponent(0.6).cgColor,
                       Obsidian.sheen.withAlphaComponent(0.35).cgColor]
        line.locations = [0, 0.3, 1]
        line.startPoint = CGPoint(x: 0.5, y: 1)
        line.endPoint = CGPoint(x: 0.5, y: 0)
        lineMask.fillColor = nil
        lineMask.strokeColor = NSColor.black.cgColor
        line.mask = lineMask
        layer?.addSublayer(line)

        layer?.addSublayer(glint.layer)

        let period = Obsidian.glintPeriod
        recurring = [
            Recurring(every: period, after: Recurring.untilNext(period) + 1.6) { [weak self] in self?.request(lap: false) },
        ]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func fit(ring: CGRect, radius: CGFloat) {
        let path = Self.outline(ring, radius)
        halo.frame = bounds
        halo.path = path
        halo.lineWidth = width
        halo.bakeGlow(shape: path, width: width)
        line.frame = bounds
        lineMask.frame = bounds
        lineMask.path = path
        lineMask.lineWidth = width

        guard ring != self.ring || radius != self.radius else { return }
        self.ring = ring
        self.radius = radius
        // a glint mid-run belongs to the old size: let it go, and wait
        glint.stop()
        settle()
    }

    override func arrived() {
        request(lap: true)
    }

    private func settle() {
        settling?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settled() }
        settling = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func settled() {
        settling = nil
        guard ring.width > 4, ring.height > 4 else { return }
        glint.fit(path: Self.outline(ring, radius), bounds: bounds)
        if let lap = pending {
            pending = nil
            run(lap: lap)
        }
    }

    private func request(lap: Bool) {
        guard !Motion.reduced else { return }
        pending = (pending ?? false) || lap
        if settling == nil { settled() }
    }

    private func run(lap: Bool) {
        passes += 1
        if lap {
            let from = glint.fraction(nearest: CGPoint(x: ring.minX, y: ring.maxY))
            glint.run(from: from, span: 1 - from, length: 0.05, duration: 1.4)
        } else {
            var dice = Tempest.Dice(passes &* 29 &+ Int(ring.width))
            let span = 0.25 + 0.15 * dice.next()
            glint.run(from: dice.next() * (1 - span), span: span, length: 0.05, duration: 2)
        }
    }
}

// MARK: - Solitude

/// Solitude: a slate hairline round the window and an ember mark on its top
/// leading corner. Focus landing on a window strikes the mark in — fast, a
/// flash — and it stays lit while the window has focus.
final class SolitudeFocusChrome: FocusChrome {
    private let line = CAShapeLayer()
    private let mark = Solitude.emberLine(width: 2)

    override init(config: WindowBorderConfig) {
        super.init(config: config)
        line.fillColor = nil
        line.strokeColor = Solitude.slate.withAlphaComponent(0.45).cgColor
        layer?.addSublayer(line)
        mark.shadowOpacity = min(1, glow) * 0.6
        layer?.addSublayer(mark)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func fit(ring: CGRect, radius: CGFloat) {
        line.frame = bounds
        line.path = Self.outline(ring, radius)
        line.lineWidth = max(1, width * 0.6)
        mark.frame = bounds
        mark.lineWidth = max(1.5, width)
        let r = min(radius, min(ring.width, ring.height) / 2)
        mark.path = Solitude.mark(at: CGPoint(x: ring.minX, y: ring.maxY), x: 1, y: -1, radius: r,
                                  arm: min(Solitude.markLength, min(ring.width, ring.height) / 3))
    }

    override func arrived() {
        guard !Motion.reduced else { return }
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.duration = 0.09
        draw.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1, 0.3, 1)
        mark.add(draw, forKey: "draw")
        let flash = CAKeyframeAnimation(keyPath: "shadowRadius")
        flash.values = [8, 3]
        flash.keyTimes = [0, 1]
        flash.duration = 0.25
        mark.add(flash, forKey: "flash")
    }
}

// MARK: - Eclipse

/// Eclipse: the slates' moonlit hairline, warming from silver at the top
/// leading corner to gold at the far one, with a gold glow; a small eclipse
/// sitting on the top leading corner, its corona turning; a bead of sunlight
/// racing round now and then, a star catching the light on the edge, and
/// every so often the corona swells and the diamond ring flashes. Focus
/// landing on a window sends the bead round at once.
final class EclipseFocusChrome: FocusChrome {
    private let halo = CAShapeLayer()
    private let line = CAGradientLayer()
    private let lineMask = CAShapeLayer()
    private let bead = CAShapeLayer()
    private let sun = CALayer()
    private let corona = CALayer()
    private let moon = CAShapeLayer()
    private let limb = CAShapeLayer()
    private let diamond = CALayer()
    private let glint = CALayer()
    private var ring: CGRect = .zero
    private var radius: CGFloat = 0
    private var timers: [Recurring] = []
    /// The eclipse's size.
    private static let moonRadius: CGFloat = 7

    override init(config: WindowBorderConfig) {
        super.init(config: config)
        halo.fillColor = nil
        halo.strokeColor = Eclipse.silver.withAlphaComponent(0.4).cgColor
        halo.shadowColor = Eclipse.gold.cgColor
        halo.shadowRadius = 8 + 7 * CGFloat(glow)
        halo.shadowOpacity = min(1, 0.85 * glow)
        halo.shadowOffset = .zero
        halo.add(breathing(from: 0.65, period: 4).slowAmbient(), forKey: "breathe")
        layer?.addSublayer(halo)

        line.colors = [Eclipse.silver.cgColor, Eclipse.silver.withAlphaComponent(0.8).cgColor, Eclipse.gold.cgColor]
        line.locations = [0, 0.45, 1]
        line.startPoint = CGPoint(x: 0, y: 1)
        line.endPoint = CGPoint(x: 1, y: 0)
        lineMask.fillColor = nil
        lineMask.strokeColor = NSColor.black.cgColor
        line.mask = lineMask
        layer?.addSublayer(line)

        bead.fillColor = nil
        bead.strokeColor = NSColor(red: 1, green: 0.95, blue: 0.8, alpha: 1).cgColor
        bead.lineCap = .round
        bead.shadowColor = Eclipse.gold.cgColor
        bead.shadowRadius = 9
        bead.shadowOpacity = 1
        bead.shadowOffset = .zero
        bead.strokeStart = 0
        bead.strokeEnd = 0
        bead.opacity = 0
        layer?.addSublayer(bead)

        // the eclipse on the corner: the corona, the moon, the sun's thin limb
        let r = Self.moonRadius
        let side = r * 1.04 / Eclipse.coronaRing
        sun.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        corona.contents = Eclipse.coronaImage
        corona.frame = sun.bounds
        corona.opacity = 0.9
        let turn = CABasicAnimation(keyPath: "transform.rotation")
        turn.fromValue = 0
        turn.toValue = CGFloat.pi * 2
        turn.duration = 90
        turn.repeatCount = .infinity
        // 4° a second: 15 frames a second is more than it needs, and uncapped
        // it was the one thing on the desktop asking for all sixty — the
        // window server composited the whole screen between every pair of
        // the wallpaper's frames for it
        corona.add(turn.slowAmbient(), forKey: "turn")
        sun.addSublayer(corona)
        let centre = CGPoint(x: side / 2, y: side / 2)
        limb.path = CGPath(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2), transform: nil)
        limb.fillColor = NSColor(red: 1, green: 0.93, blue: 0.75, alpha: 1).cgColor
        limb.shadowColor = Eclipse.gold.cgColor
        limb.shadowRadius = 4
        limb.shadowOpacity = 1
        limb.shadowOffset = .zero
        sun.addSublayer(limb)
        // the moon a little off the sun's centre, leaving a crescent lit
        moon.path = CGPath(ellipseIn: CGRect(x: centre.x - r * 0.97 - 1.4, y: centre.y - r * 0.97 + 1.2,
                                             width: r * 1.94, height: r * 1.94), transform: nil)
        moon.fillColor = Eclipse.night.cgColor
        sun.addSublayer(moon)
        layer?.addSublayer(sun)

        diamond.contents = Arcane.twinkle
        diamond.bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
        diamond.opacity = 0
        layer?.addSublayer(diamond)
        glint.contents = Arcane.twinkle
        glint.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        glint.opacity = 0
        layer?.addSublayer(glint)

        timers = [
            Recurring(every: 7, after: 2.5) { [weak self] in self?.runBead() },
            Recurring(every: 4.5, after: 1.2) { [weak self] in self?.twinkle() },
            Recurring(every: 12, after: 6) { [weak self] in self?.flare() },
        ]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func fit(ring: CGRect, radius: CGFloat) {
        self.ring = ring
        self.radius = radius
        let path = Self.outline(ring, radius)
        halo.frame = bounds
        halo.path = path
        halo.lineWidth = width
        halo.bakeGlow(shape: path, width: width)
        line.frame = bounds
        lineMask.frame = bounds
        lineMask.path = path
        lineMask.lineWidth = width
        bead.frame = bounds
        bead.path = path
        bead.lineWidth = width + 1.4
        bead.bakeGlow(shape: path, width: width)
        // on the top leading corner's curve
        let inset = min(radius, min(ring.width, ring.height) / 2) * 0.29
        sun.position = CGPoint(x: ring.minX + inset, y: ring.maxY - inset)
    }

    override func arrived() {
        runBead()
        swell(by: 1.25, over: 0.9)
    }

    private func runBead() {
        let length: CGFloat = 0.08
        let start = CAKeyframeAnimation(keyPath: "strokeStart")
        start.values = [0, 1 - length]
        let end = CAKeyframeAnimation(keyPath: "strokeEnd")
        end.values = [length, 1]
        let show = CAKeyframeAnimation(keyPath: "opacity")
        show.values = [0, 1, 1, 0]
        show.keyTimes = [0, 0.08, 0.85, 1]
        let group = CAAnimationGroup()
        group.animations = [start, end, show]
        group.duration = 1.6
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.3, 1)
        bead.add(group, forKey: "bead")
    }

    private func swell(by scale: CGFloat, over duration: Double) {
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = [1, scale, 1]
        grow.keyTimes = [0, 0.3, 1]
        grow.duration = duration
        grow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sun.add(grow, forKey: "swell")
    }

    /// A star catching the light somewhere along the top or bottom edge.
    private func twinkle() {
        guard ring.width > 60 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glint.position = CGPoint(x: ring.minX + ring.width * CGFloat.random(in: 0.2...0.9),
                                 y: Bool.random() ? ring.maxY : ring.minY)
        CATransaction.commit()
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.values = [0, 1, 0.3, 0.9, 0]
        flash.keyTimes = [0, 0.2, 0.45, 0.6, 1]
        flash.duration = 0.9
        glint.add(flash, forKey: "twinkle")
    }

    /// The corona swells and the diamond ring flashes on the sun's edge.
    private func flare() {
        swell(by: 1.18, over: 1.6)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        diamond.position = CGPoint(x: sun.position.x + Self.moonRadius * 0.7, y: sun.position.y - Self.moonRadius * 0.7)
        CATransaction.commit()
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.values = [0, 1, 0.4, 0]
        flash.keyTimes = [0, 0.18, 0.5, 1]
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = [0.3, 1.2, 0.8]
        let turn = CABasicAnimation(keyPath: "transform.rotation")
        turn.fromValue = 0
        turn.toValue = CGFloat.pi / 4
        let burst = CAAnimationGroup()
        burst.animations = [flash, grow, turn]
        burst.duration = 1.1
        burst.beginTime = CACurrentMediaTime() + 0.25
        burst.fillMode = .backwards
        diamond.add(burst, forKey: "diamond")
    }
}
