import AppKit

/// The bar cut as one of the theme's panels (`[bar] shape = "panel"`): a plate
/// set in from the frame's sides, its corners the theme's — Arcane's scooped,
/// Neon's cut — hanging from the frame on curved fillets, or floating a little
/// clear of it for a theme whose menus float.
///
/// The bar's window keeps its full width: the plate is the shape its glass, its
/// tint and its mask are cut to, and the widgets are kept inside it.
enum BarPlate {
    /// How far the plate is set in from each side of the bar's strip.
    static let gap: CGFloat = 14
    /// How far a floating plate stands off the frame's edge.
    static let float: CGFloat = 5

    /// The outline for a bar on `edge`, or nil when the bar is a plain strip.
    static func style(_ viewModel: BarViewModel, edge: BarEdge) -> PanelStyle? {
        guard viewModel.appearance.panelShape,
              var style = viewModel.panelStyle(for: edge == .top ? .top : .bottom) else { return nil }
        // fillets no wider than the gap they curve across
        style.filletRadius = min(style.filletRadius, gap)
        return style
    }

    /// The plate inside the bar's strip `bar`.
    static func rect(in bar: CGRect, edge: BarEdge, style: PanelStyle) -> CGRect {
        var plate = bar.insetBy(dx: gap, dy: 0)
        guard style.attachment == .none else { return plate }
        switch edge {
        case .top: plate.size.height -= float
        case .bottom: plate.origin.y += float; plate.size.height -= float
        }
        return plate
    }

    static func path(in bar: CGRect, edge: BarEdge, style: PanelStyle) -> CGPath {
        PanelGeometry.path(in: rect(in: bar, edge: edge, style: style), style: style)
    }

    /// Room to keep the widgets inside the plate and clear of its corners.
    static func insets(edge: BarEdge, style: PanelStyle) -> (side: CGFloat, top: CGFloat, bottom: CGFloat) {
        let corner = max(style.notch, style.cut, style.hud, style.radius * 0.4)
        let off = style.attachment == .none ? float : 0
        return (gap + min(corner, 16) * 0.6, edge == .top ? off : 0, edge == .bottom ? off : 0)
    }
}
