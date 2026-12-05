import AppKit

/// The row of tabs above the address bar, and a + at its end. Tabs share the
/// width, up to a comfortable most; past that they shrink to a least and the
/// row clips.
final class TabStrip: NSView {
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onNew: (() -> Void)?

    private var pills: [TabPill] = []
    private let newButton = NSButton(title: "+", target: nil, action: nil)
    private var theme = KShellTheme()

    private static let widest: CGFloat = 230
    private static let narrowest: CGFloat = 64
    private static let gap: CGFloat = 5

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        newButton.isBordered = false
        newButton.target = self
        newButton.action = #selector(newTab)
        newButton.toolTip = "New tab (⌘T)"
        addSubview(newButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    struct Item {
        var title: String
        var loading: Bool
    }

    func update(_ items: [Item], selected: Int, theme: KShellTheme) {
        self.theme = theme
        while pills.count < items.count {
            let pill = TabPill()
            pill.onSelect = { [weak self, weak pill] in
                guard let self, let pill, let i = self.pills.firstIndex(where: { $0 === pill }) else { return }
                self.onSelect?(i)
            }
            pill.onClose = { [weak self, weak pill] in
                guard let self, let pill, let i = self.pills.firstIndex(where: { $0 === pill }) else { return }
                self.onClose?(i)
            }
            addSubview(pill)
            pills.append(pill)
        }
        while pills.count > items.count {
            pills.removeLast().removeFromSuperview()
        }
        for (i, item) in items.enumerated() {
            pills[i].show(title: item.title, loading: item.loading, selected: i == selected, theme: theme)
        }
        newButton.attributedTitle = NSAttributedString(
            string: "+", attributes: [.foregroundColor: theme.dim, .font: theme.font(16)])
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let height = bounds.height
        let plus = height
        let count = CGFloat(pills.count)
        let room = bounds.width - plus - Self.gap - max(0, count - 1) * Self.gap
        let width = count == 0 ? 0 : min(Self.widest, max(Self.narrowest, (room / count).rounded(.down)))
        var x: CGFloat = 0
        for pill in pills {
            pill.frame = NSRect(x: x, y: 0, width: width, height: height)
            x += width + Self.gap
        }
        newButton.frame = NSRect(x: min(x, bounds.width - plus), y: 0, width: plus, height: height)
    }

    @objc private func newTab() { onNew?() }
}

/// One tab: its title, and a × while it's chosen or under the pointer.
private final class TabPill: NSView {
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?

    private let label = NSTextField(labelWithString: "")
    private let closeButton = NSButton(title: "×", target: nil, action: nil)
    private var selected = false
    private var hovering = false {
        didSet { closeButton.isHidden = !(selected || hovering) }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        label.lineBreakMode = .byTruncatingTail
        label.cell?.truncatesLastVisibleLine = true
        closeButton.isBordered = false
        closeButton.target = self
        closeButton.action = #selector(close)
        closeButton.toolTip = "Close tab (⌘W)"
        addSubview(label)
        addSubview(closeButton)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(title: String, loading: Bool, selected: Bool, theme: KShellTheme) {
        self.selected = selected
        label.stringValue = title
        label.font = theme.font(12)
        // A loading page's title in the accent, so a slow tab is visible from any other.
        label.textColor = loading ? theme.accent : selected ? theme.foreground : theme.dim
        layer?.backgroundColor = theme.foreground.withAlphaComponent(selected ? 0.14 : 0.05).cgColor
        layer?.borderWidth = selected ? 1 : 0
        layer?.borderColor = theme.accent.withAlphaComponent(0.35).cgColor
        closeButton.attributedTitle = NSAttributedString(
            string: "×", attributes: [.foregroundColor: theme.dim, .font: theme.font(14)])
        closeButton.isHidden = !(selected || hovering)
        toolTip = title
    }

    override func layout() {
        super.layout()
        let close: CGFloat = 20
        closeButton.frame = NSRect(x: bounds.width - close - 4, y: (bounds.height - close) / 2, width: close, height: close)
        let labelHeight = label.intrinsicContentSize.height
        label.frame = NSRect(x: 10, y: (bounds.height - labelHeight) / 2,
                             width: max(0, bounds.width - 10 - close - 6), height: labelHeight)
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with event: NSEvent) { onSelect?() }

    /// A middle click closes, as in every other browser.
    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 { onClose?() }
    }

    @objc private func close() { onClose?() }
}
