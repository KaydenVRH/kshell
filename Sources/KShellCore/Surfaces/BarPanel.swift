import AppKit
import QuartzCore
import SwiftUI

/// The bar's root view.
///
/// The window is taller than the bar: besides the slack used for the auto-hide
/// reveal it also carries the *sheet* area below the bar (the media centre), so
/// a sheet is drawn with the bar's own vibrancy material rather than a second
/// material view that can never match it. The mask keeps that area invisible
/// until a sheet is open, and this view only claims hit-testing where something
/// is actually visible — so clicks pass through the reserved space.
final class BarRootView: NSView {
    /// Regions (this view's coordinates) that should receive mouse events.
    var visibleRects: [NSRect] = []

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = superview.map { convert(point, from: $0) } ?? point
        guard visibleRects.contains(where: { $0.contains(local) }) else { return nil }
        return super.hitTest(point)
    }
}

/// A decorationless, non-activating panel pinned to an edge of one display.
/// This is the macOS analog of Quickshell's `PanelWindow`. Supports auto-hide
/// by sliding off the screen edge, and sheets that slide down out of the bar.
public final class BarPanel: NSPanel {
    public let targetScreen: NSScreen
    public let autohideEnabled: Bool
    public let revealZone: CGFloat
    public let hideDelay: TimeInterval
    public private(set) var isRevealed: Bool
    /// Where the bar's visible rectangle actually is. This is the shown frame
    /// with the frame's margins already folded in, so anything hanging off the
    /// bar should measure from here rather than from the raw config.
    public var visibleFrame: NSRect { shownFrame }

    private let shownFrame: NSRect
    /// The bar's frame while hidden. The window's frame is derived from whichever
    /// of these applies, plus however much sheet is actually in use.
    private let hiddenFrame: NSRect

    /// Slack kept beyond the screen edge so the reveal's overshoot cannot lift
    /// the bar off the edge (which reads as the bar floating for a moment).
    static let revealBleed: CGFloat = 16
    /// How much room the sheet area takes in the *container*. The container keeps
    /// this size at all times so the bar's and the sheet's coordinates never
    /// move; the window around it grows only as far as the open sheet reaches.
    static let sheetAllowance: CGFloat = 380
    /// Corner radius on a sheet's free corners.
    static let sheetRadius: CGFloat = 22
    /// Height the sheet collapses to when closed. Not zero: the mask always
    /// carries the sheet subpath so its structure never changes (see `maskPath`).
    static let sheetClosedHeight: CGFloat = 0.25

    // Sheet state.
    private var sheetEdge: BarEdge = .top
    private var barSize = NSSize.zero
    private var barRadius: CGFloat = 0
    private var barInset: CGFloat = 0
    /// The bar's outline when it's cut as a panel (`BarPlate`).
    private var plate: PanelStyle?
    /// How the bar is cut. The styles that draw their own glass leave the
    /// window a plain, clear strip.
    private var style: BarStyle = .strip
    /// The display's notch, kept clear (0 without one).
    private var notchWidth: CGFloat = 0
    private weak var viewModel: BarViewModel?

    /// Which display this bar is on, as the notch's wings know it.
    var displayKey: String { BarPanel.displayKey(targetScreen) }

    static func displayKey(_ screen: NSScreen) -> String {
        FullscreenWatch.displayID(screen).map { String($0) } ?? screen.localizedName
    }

    /// How a panel hangs from this bar: its free edge, where along it its
    /// surface runs, and — for the notch — that the wings stretch to meet it.
    func hang(occupy: @escaping (ObjectIdentifier, ClosedRange<CGFloat>?) -> Void) -> BarHang {
        let bar = shownFrame
        let screen = targetScreen.frame
        let notch = notchWidth > 0 ? (screen.midX - notchWidth / 2)...(screen.midX + notchWidth / 2) : nil
        var hang = BarHang(side: sheetEdge == .top ? .below : .above,
                           line: sheetEdge == .top ? bar.minY : bar.maxY,
                           spans: [], stretches: false, black: false, notch: notch,
                           bar: bar.minX...bar.maxX, screen: targetScreen, display: displayKey,
                           occupy: occupy, absorb: { [weak self] in self?.absorb() })
        func span(_ low: CGFloat, _ high: CGFloat) -> [ClosedRange<CGFloat>] { high > low ? [low...high] : [] }
        switch style {
        case .strip, .float:
            hang.spans = span(bar.minX + barRadius, bar.maxX - barRadius)
        case .plate:
            let inset = plate.map { BarPlate.insets(edge: sheetEdge, style: $0).side } ?? BarPlate.gap
            hang.spans = span(bar.minX + inset, bar.maxX - inset)
        case .split:
            // the two halves, either side of the notch (or a narrow gap)
            let middle = notchWidth > 0 ? notchWidth / 2 + 10 : 7
            hang.spans = span(bar.minX + 11, screen.midX - middle - 11) + span(screen.midX + middle + 11, bar.maxX - 11)
        case .notch:
            hang.line = bar.minY + 3
            hang.stretches = true
            hang.black = true
        case .dock:
            if let dock = BarAnchors.shared.rect(of: "dock", on: targetScreen) {
                hang.spans = span(dock.minX + 16, dock.maxX - 16)
                hang.line = dock.maxY
            }
        case .pills, .bare:
            break
        }
        return hang
    }
    private var sheetAlign: OverlayAlign = .leading
    private var sheetWidth: CGFloat = 460
    private var sheetContentHeight: CGFloat = 306
    public private(set) var sheetHeight: CGFloat = 0
    /// The fixed-size view holding the bar and the sheet area. The window clips
    /// whatever part of it is not in use.
    private weak var container: BarRootView?
    /// Steps the sheet's slide (content and glass together) frame by frame.
    private var sheetClock: FrameClock?
    /// The bar sliding in from the edge or out past it: 1 is shown. A spring,
    /// stepped with the glass under it (see `setRevealed`).
    private var slide = SpringValue(1)
    private var slideClock: FrameClock?
    /// The display's surface holder, when it is providing the glass for this bar
    /// (and the sheet hanging off it). The ShellController wires this up.
    public weak var surface: ScreenBorderPanel?
    /// `true` when the glass comes from the surface holder rather than this
    /// window's own material view. Keeps the bar and the frame one material.
    public var usesSharedSurface = false
    private let maskLayer = CAShapeLayer()
    /// Holds the sheet's content and clips it to the region *below* the bar. The
    /// content slides down out of the bar, so without this clip it would ride up
    /// over the bar while the sheet is still on its way out.
    private let sheetClip = NSView()
    private weak var sheetView: NSView?

    /// The bar's window frame: the bar itself, slack past the screen edge, and
    /// room for the sheet that is *currently* open — and no more.
    ///
    /// That last part matters. A transparent window still swallows clicks, and
    /// `hitTest` returning nil does not pass them through, so reserving room for
    /// a closed sheet would leave a dead strip on screen.
    static func windowFrame(visible: NSRect, edge: BarEdge, sheetHeight: CGFloat) -> NSRect {
        switch edge {
        case .top:
            return NSRect(x: visible.minX, y: visible.minY - sheetHeight,
                          width: visible.width,
                          height: visible.height + revealBleed + sheetHeight)
        case .bottom:
            return NSRect(x: visible.minX, y: visible.minY - revealBleed,
                          width: visible.width,
                          height: visible.height + revealBleed + sheetHeight)
        }
    }

    /// The window frame for the current reveal state and sheet height.
    private func windowFrame(revealed: Bool, sheetHeight height: CGFloat) -> NSRect {
        BarPanel.windowFrame(visible: revealed ? shownFrame : hiddenFrame,
                             edge: sheetEdge,
                             sheetHeight: height)
    }

    public init(screen: NSScreen, appearance: BarConfig, viewModel: BarViewModel) {
        self.targetScreen = screen
        self.autohideEnabled = appearance.autohide
        self.revealZone = CGFloat(appearance.autohideZone)
        self.hideDelay = appearance.autohideDelay

        let shown = BarPanel.frame(for: screen, appearance: appearance)
        let hidden = BarPanel.hiddenFrame(for: screen, appearance: appearance, shown: shown)
        self.shownFrame = shown
        self.hiddenFrame = hidden
        self.isRevealed = !appearance.autohide
        self.slide = SpringValue(appearance.autohide ? 0 : 1)

        super.init(
            contentRect: BarPanel.windowFrame(
                visible: appearance.autohide ? hidden : shown,
                edge: appearance.edge,
                sheetHeight: 0
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Light themes need a light appearance, or the material keeps the dark
        // system blur under a light tint.
        self.appearance = appearance.background.vibrancyAppearance
        configure(
            appearance: appearance,
            viewModel: viewModel,
            size: shown.size,
            notchWidth: BarPanel.notchWidth(for: screen, config: appearance)
        )
    }

    /// The gap (in points) to keep clear in the centre of the bar for the
    /// display's notch. Auto-detected from the screen unless overridden.
    public static func notchWidth(for screen: NSScreen, config: BarConfig) -> CGFloat {
        if let override = config.notchWidth { return CGFloat(override) }
        guard screen.safeAreaInsets.top > 0 else { return 0 }
        let left = screen.auxiliaryTopLeftArea?.width ?? 0
        let right = screen.auxiliaryTopRightArea?.width ?? 0
        let width = screen.frame.width - left - right
        return width > 0 ? width : 0
    }

    static func frame(for screen: NSScreen, appearance: BarConfig) -> NSRect {
        let height = appearance.height
        let width = screen.frame.width - appearance.marginX * 2
        let x = screen.frame.minX + appearance.marginX
        // Float hangs below the notch rather than round it.
        let notch = appearance.style.dropsBelowNotch ? screen.safeAreaInsets.top : 0
        let y: CGFloat
        switch appearance.edge {
        case .top:    y = screen.frame.maxY - height - appearance.marginY - notch
        case .bottom: y = screen.frame.minY + appearance.marginY
        }
        return NSRect(x: x, y: y, width: max(width, 0), height: height)
    }

    /// Frame used while hidden: only `autohide_peek` points remain on screen.
    static func hiddenFrame(for screen: NSScreen, appearance: BarConfig, shown: NSRect) -> NSRect {
        let peek = CGFloat(appearance.autohidePeek)
        let y: CGFloat
        switch appearance.edge {
        case .top:    y = screen.frame.maxY - peek
        case .bottom: y = screen.frame.minY - shown.height + peek
        }
        return NSRect(x: shown.minX, y: y, width: shown.width, height: shown.height)
    }

    private func configure(appearance: BarConfig, viewModel: BarViewModel, size: NSSize, notchWidth: CGFloat) {
        // `isFloatingPanel` forces the level to .floating, so set it first and
        // the level after — otherwise the bar ends up at level 3.
        isFloatingPanel = true
        // One above the surface holder (the glass and the frame), one below the
        // launchers.
        level = WindowLevel.bar
        isOpaque = false
        backgroundColor = .clear
        style = appearance.style
        // the floating shapes cast a shadow, cut to what is drawn
        hasShadow = style.castsShadow
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = false
        // No `.fullScreenAuxiliary`: the bar steps aside for full-screen apps.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        sheetEdge = appearance.edge
        barSize = size
        barRadius = style.drawsOwnGlass ? 0 : CGFloat(appearance.cornerRadius)
        barInset = CGFloat(appearance.paddingX)
        plate = BarPlate.style(viewModel, edge: appearance.edge)
        self.notchWidth = notchWidth
        self.viewModel = viewModel

        // The container holds every surface at a fixed size, anchored to the end
        // of the window the bar hangs from, so the bar's and the sheet's
        // coordinates never move. The window around it is only ever as tall as
        // what is actually on screen, and clips the rest — a transparent window
        // still swallows clicks, so leaving room for a closed sheet would put a
        // dead strip over the desktop.
        let containerSize = NSSize(
            width: size.width,
            height: size.height + Self.revealBleed + Self.sheetAllowance
        )
        let root = NSView(frame: NSRect(origin: .zero, size: frame.size))
        root.wantsLayer = true

        let container = BarRootView(frame: NSRect(
            x: 0,
            y: appearance.edge == .top ? root.frame.height - containerSize.height : 0,
            width: containerSize.width,
            height: containerSize.height
        ))
        container.wantsLayer = true
        container.autoresizingMask = appearance.edge == .top ? [.minYMargin] : [.maxYMargin]
        root.addSubview(container)
        self.container = container

        let barFrame = barFrameInContainer

        // When a surface holder is providing the glass this view is left out
        // entirely: two nearby material views never render the same, which is
        // exactly the seam this avoids.
        if appearance.blur && !usesSharedSurface && !style.drawsOwnGlass {
            let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: containerSize))
            effect.autoresizingMask = []
            effect.material = .hudWindow
            effect.blendingMode = .behindWindow
            effect.state = .active
            container.addSubview(effect)
        }

        let host = NSHostingView(rootView: BarView(
            viewModel: viewModel,
            notchWidth: notchWidth,
            style: style,
            display: BarPanel.displayKey(targetScreen),
            originX: BarPanel.frame(for: targetScreen, appearance: appearance).minX,
            shapesChanged: { [weak self] in self?.shapesChanged() }
        ))
        host.frame = barFrame
        host.autoresizingMask = []
        container.addSubview(host)

        // Everything the sheet draws lives in here, confined to below the bar.
        sheetClip.frame = sheetFrameInContainer(sheetContentHeight)
        sheetClip.wantsLayer = true
        sheetClip.layer?.masksToBounds = true
        sheetClip.autoresizingMask = []
        container.addSubview(sheetClip)

        // The mask shapes both the bar and (when open) the sheet out of the same
        // material.
        // The clip for the bar's own content: static, since the sheet's slide
        // (and the glass that follows it) happens in the surface holder.
        maskLayer.fillRule = .nonZero
        maskLayer.path = maskPath()
        container.layer?.mask = maskLayer
        container.layer?.masksToBounds = false

        contentView = root
        updateHitRegion()
    }

    // MARK: - sheet geometry (container coordinates, origin bottom-left)

    private var barFrameInContainer: NSRect {
        switch sheetEdge {
        case .top:
            return NSRect(x: 0, y: Self.sheetAllowance, width: barSize.width, height: barSize.height)
        case .bottom:
            return NSRect(x: 0, y: Self.revealBleed, width: barSize.width, height: barSize.height)
        }
    }

    /// Where the sheet lives: aligned along the bar, `height` tall. The sheet's
    /// view is laid out at its full size and never re-laid out — the mask is
    /// what reveals it — so the reveal cannot squish the content.
    private func sheetFrameInContainer(_ height: CGFloat) -> NSRect {
        let bar = barFrameInContainer
        // Clear the bar's rounded corners, or the sheet's square shoulder would
        // sit under one and leave a notch.
        let inset = max(barInset, barRadius + 2)
        let width = min(sheetWidth, max(bar.width - inset * 2, 60))
        let x: CGFloat
        switch sheetAlign {
        case .leading:  x = inset
        case .trailing: x = bar.width - inset - width
        case .center:   x = (bar.width - width) / 2
        }
        switch sheetEdge {
        case .top:    return NSRect(x: x, y: bar.minY - height, width: width, height: height)
        case .bottom: return NSRect(x: x, y: bar.maxY, width: width, height: height)
        }
    }

    /// The sheet's view sits inside `sheetClip` at the clip's origin: full size,
    /// no offset. Sliding is applied as an offset from here.
    private var sheetContentRestingFrame: NSRect {
        let sheet = sheetFrameInContainer(sheetContentHeight)
        return NSRect(x: 0, y: 0, width: sheet.width, height: sheetContentHeight)
    }

    /// Size/placement of the sheet, from config.
    public func configureSheet(width: CGFloat, contentHeight: CGFloat, align: OverlayAlign) {
        sheetWidth = width
        sheetContentHeight = contentHeight
        sheetAlign = align
        sheetClip.frame = sheetFrameInContainer(sheetContentHeight)
        if let sheetView {
            sheetView.frame = sheetContentRestingFrame
        }
        maskLayer.path = maskPath()
        publishSurface()
    }

    /// The bar's own shape, plus the sheet's resting area: where the bar's and
    /// the sheet's content are allowed to draw.
    ///
    /// All four of the bar's corners are turned (it floats inside the frame); the
    /// sheet rounds only its outward corners, so where it meets the bar the two
    /// join squarely and read as one surface.
    private func maskPath() -> CGPath {
        let path = CGMutablePath()
        let barIsUppermost = sheetEdge == .top
        // The bar floats inside the frame, so all four of its corners are free
        // and turned. The sheet hangs from it, so only the sheet's outward
        // corners are rounded and they meet the bar's edge squarely.
        if let plate {
            path.addPath(BarPlate.path(in: barFrameInContainer, edge: sheetEdge, style: plate))
        } else {
            path.addPath(BarPanel.roundedPath(
                barFrameInContainer,
                topRadius: barRadius,
                bottomRadius: barRadius
            ))
        }
        path.addPath(BarPanel.roundedPath(
            sheetFrameInContainer(sheetContentHeight),
            topRadius: barIsUppermost ? 0 : SheetShape.defaultRadius,
            bottomRadius: barIsUppermost ? SheetShape.defaultRadius : 0
        ))
        return path
    }

    /// Tell the surface holder where the bar is and where the sheet's glass
    /// rests, so the glass it draws follows both. Public so the ShellController
    /// can hand over a freshly created surface.
    public func publishSurface() {
        guard usesSharedSurface, let surface, let container else { return }
        publishBar()
        surface.configureSheet(convertToScreen(container.convert(sheetFrameInContainer(sheetContentHeight), to: nil)))
    }

    /// Only where the bar is: what changes from frame to frame as it slides.
    private func publishBar() {
        guard usesSharedSurface, let surface, let container else { return }
        func onScreen(_ rect: NSRect) -> NSRect {
            convertToScreen(container.convert(rect, to: nil))
        }
        // a style with its own glass takes none from the frame
        var bar = onScreen(barFrameInContainer)
        if style.drawsOwnGlass {
            bar = NSRect(x: bar.minX, y: sheetEdge == .top ? bar.minY : bar.maxY, width: bar.width, height: 0)
        }
        surface.setBarFrame(bar, plate: plate.map { ($0, sheetEdge) })
    }

    private static func roundedPath(_ rect: NSRect, topRadius: CGFloat, bottomRadius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let tr = max(0, min(topRadius, rect.height / 2))
        let br = max(0, min(bottomRadius, rect.height / 2))
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + br))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - tr))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY),
                    tangent2End: CGPoint(x: rect.minX + tr, y: rect.maxY), radius: tr)
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.maxY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
                    tangent2End: CGPoint(x: rect.maxX, y: rect.maxY - tr), radius: tr)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + br))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
                    tangent2End: CGPoint(x: rect.maxX - br, y: rect.minY), radius: br)
        path.addLine(to: CGPoint(x: rect.minX + br, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                    tangent2End: CGPoint(x: rect.minX, y: rect.minY + br), radius: br)
        path.closeSubpath()
        return path
    }

    private func updateHitRegion() {
        var rects = [barFrameInContainer]
        if sheetHeight > 0 { rects.append(sheetFrameInContainer(sheetHeight)) }
        container?.visibleRects = rects
    }

    /// Install/remove the view shown inside the sheet area.
    public func setSheetView(_ view: NSView?) {
        sheetView?.removeFromSuperview()
        sheetView = view
        guard let view else { return }
        sheetClip.frame = sheetFrameInContainer(sheetContentHeight)
        view.frame = sheetContentRestingFrame
        view.autoresizingMask = []
        sheetClip.addSubview(view)
    }

    /// Open (or close, with 0) the sheet. The mask's sheet edge and the content
    /// both travel downward only, from behind the bar to their resting place, so
    /// the sheet reads as one piece sliding down.
    public func setSheetHeight(_ height: CGFloat, animated: Bool) {
        let previous = sheetHeight
        sheetHeight = height
        updateHitRegion()

        // The content keeps its size and only moves, so nothing re-lays out. It
        // starts fully behind the bar (offset by its own height) and slides down
        // into the clip, which is what makes it emerge from under the bar.
        let resting = sheetContentRestingFrame
        // Toward the screen interior is down; away from it is back behind the bar.
        let slide: CGFloat = sheetEdge == .top ? 1 : -1

        let opening = height > previous
        let windowTarget = windowFrame(revealed: isRevealed, sheetHeight: height)
        guard animated, !Motion.reduced, previous != height else {
            sheetClock?.stop()
            sheetClock = nil
            setFrame(windowTarget, display: true)
            sheetView?.frame = resting
            surface?.setSheetOffset(slide * max(0, sheetContentHeight - height))
            return
        }
        // Opening: grow the window first, so the sheet has room to slide into.
        // Closing: shrink only after it has finished collapsing, otherwise the
        // window would clip the content while it is still sliding.
        if opening {
            setFrame(windowTarget, display: true)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20 + 0.06) { [weak self] in
                guard let self, self.sheetHeight == height else { return }
                self.setFrame(windowTarget, display: true)
            }
        }

        // One clock drives both the content and the surface's glass, and it sets
        // their model geometry each tick rather than animating them. That is
        // deliberate: the window server renders an effect view's blur from the
        // layer's model geometry, so neither an animated mask nor an animating
        // view frame moves the blur — only per-frame model changes do. Without
        // this the glass snapped out at full size and left a bare sheet sitting
        // under the content as it slid.
        let duration: TimeInterval = opening ? 0.27 : 0.17
        // turned round half-way, it starts from where it is, not from the end
        // it was heading for
        let from = sheetShown ?? previous
        let to = height
        var elapsed = 0.0
        sheetClock?.stop()
        let clock = FrameClock(screen: targetScreen) { [weak self] dt in
            guard let self else { return false }
            elapsed += dt
            let t = min(1, elapsed / duration)
            let eased = SlideEasing.value(t, opening: opening)
            let current = from + (to - from) * eased
            self.sheetShown = t >= 1 ? nil : current
            let offset = max(0, self.sheetContentHeight - current)
            self.sheetView?.frame = resting.offsetBy(dx: 0, dy: slide * offset)
            self.surface?.setSheetOffset(slide * offset)
            return t < 1
        }
        sheetClock = clock
        clock.start()
    }

    /// How much of the sheet is out while it slides; nil at rest.
    private var sheetShown: CGFloat?

    /// A panel has folded back up into the notch: its wings take the knock
    /// — squashed up sharply the way the panel was going, then home on a firm
    /// spring — so the two read as one thing.
    func absorb() {
        guard !Motion.reduced, isVisible, isRevealed, style == .notch else { return }
        viewModel?.absorb(display: displayKey)
    }

    public func present() {
        orderFrontRegardless()
        if hasShadow { DispatchQueue.main.async { [weak self] in self?.invalidateShadow() } }
    }

    /// The drawn shapes moved or resized: the shadow follows them, through
    /// the spring that carries them there and once more when it settles.
    private var shadowPending = false
    private func shapesChanged() {
        guard hasShadow, !shadowPending else { return }
        shadowPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.shadowPending = false
            self?.invalidateShadow()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.invalidateShadow() }
    }

    public func dismiss() {
        orderOut(nil)
    }

    /// Slide the bar in, or out past its edge.
    ///
    /// The window and the glass under it (which lives in the frame's window)
    /// are stepped together, frame by frame: an animated window frame left
    /// the glass where it was until the slide was over. And it is a spring
    /// rather than a curve, so a pointer that leaves and comes back turns the
    /// bar round mid-way instead of starting it over.
    public func setRevealed(_ revealed: Bool, animated: Bool) {
        let target: Double = revealed ? 1 : 0
        guard isRevealed != revealed || (slide.target != target && slideClock == nil) else { return }
        isRevealed = revealed
        slide.target = target
        guard animated, !Motion.reduced else {
            slideClock?.stop()
            slideClock = nil
            slide.settle()
            placeSlide()
            publishSurface()
            return
        }
        guard slideClock == nil else { return }
        let clock = FrameClock(screen: targetScreen) { [weak self] dt in
            guard let self else { return false }
            self.slide.advance(by: dt, spring: self.isRevealed ? .barReveal : .barHide)
            let done = self.slide.isSettled
            if done { self.slide.settle() }
            self.placeSlide()
            if done {
                self.slideClock = nil
                self.publishSurface()
            }
            return !done
        }
        slideClock = clock
        clock.start()
    }

    /// The window, and the glass under the bar, where the slide has them.
    private func placeSlide() {
        let shown = windowFrame(revealed: true, sheetHeight: sheetHeight)
        let hidden = windowFrame(revealed: false, sheetHeight: sheetHeight)
        let away = CGFloat(1 - slide.value)
        setFrame(shown.offsetBy(dx: 0, dy: (hidden.minY - shown.minY) * away), display: true)
        publishBar()
    }

    /// How many regions currently accept clicks (1 = the bar, 2 = bar + sheet).
    public var hitRegionCount: Int { container?.visibleRects.count ?? 0 }

    /// Whether the pointer is currently over this bar's shown area.
    public func containsMouseLocation() -> Bool {
        NSMouseInRect(NSEvent.mouseLocation, shownFrame, false)
    }

    /// Whether the pointer is inside this bar's reveal zone at its screen edge.
    public func mouseInRevealZone() -> Bool {
        let mouse = NSEvent.mouseLocation
        let screen = targetScreen.frame
        guard mouse.x >= screen.minX, mouse.x <= screen.maxX else { return false }
        return mouse.y >= screen.maxY - revealZone
    }

    /// Without this, AppKit clamps the panel below the menu bar / notch to keep
    /// it inside the screen's visible frame. We need it at the very top edge.
    public override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    public override var canBecomeKey: Bool { true }
}
