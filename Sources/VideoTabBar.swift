import AppKit

/// An overlay on the video. The list and playback state belong to the controller.
final class VideoTabBar: NSView {
    static let barHeight: CGFloat = 40
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onNew: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onActivity: (() -> Void)?

    private let backdrop: NSView
    private let viewport = NSView()
    private let add = ActionButton("plus", "在新标签页中打开当前视频", size: 15)
    private let left = ActionButton("chevron.left", "向左滚动标签栏", size: 12)
    private let right = ActionButton("chevron.right", "向右滚动标签栏", size: 12)
    private let separator = NSBox()
    private let gap: CGFloat = 4
    private var tabs: [Tab] = []
    private var selected = 0
    private var revealSelection = false
    private var down: NSPoint?
    private weak var pressedButton: ActionButton?
    var trackingClick: Bool { down != nil || pressedButton != nil }

    override init(frame: NSRect) {
        // Only the background takes on the glass effect. Labels, symbols and
        // hit regions stay independent of its tint, blur and accessibility mode.
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .clear
            glass.cornerRadius = 0
            glass.contentView = NSView()
            backdrop = glass
        } else {
            let blur = NSVisualEffectView()
            blur.material = .titlebar
            blur.blendingMode = .withinWindow
            blur.state = .active
            backdrop = blur
        }
        super.init(frame: frame)
        wantsLayer = true
        backdrop.setAccessibilityElement(false)
        addSubview(backdrop)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(updateMaterial),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        updateMaterial()
        viewport.clipsToBounds = true
        viewport.autoresizesSubviews = false
        separator.boxType = .separator
        [viewport, left, right, add, separator].forEach(addSubview)
        add.run = { [weak self] _ in
            self?.onActivity?()
            self?.onNew?()
        }
        left.run = { [weak self] _ in self?.page(-1) }
        right.run = { [weak self] _ in self?.page(1) }
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateMaterial()
    }

    @objc private func updateMaterial() {
        let workspace = NSWorkspace.shared
        let solid = workspace.accessibilityDisplayShouldReduceTransparency ||
            workspace.accessibilityDisplayShouldIncreaseContrast
        backdrop.isHidden = solid
        layer?.backgroundColor = solid ? NSColor.windowBackgroundColor.cgColor : nil
        separator.alphaValue = solid ? 1 : 0.28
        guard !solid else { return }
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        if #available(macOS 26.0, *), let glass = backdrop as? NSGlassEffectView {
            glass.tintColor = dark ? .black.withAlphaComponent(0.47) : .white.withAlphaComponent(0.54)
        } else if let blur = backdrop as? NSVisualEffectView {
            blur.maskImage = NSImage(size: NSSize(width: 1, height: 1), flipped: false) { rect in
                NSColor.white.withAlphaComponent(dark ? 0.67 : 0.60).setFill()
                rect.fill()
                return true
            }
        }
    }

    func setDuplicateHint(_ hint: String) {
        add.setIcon("plus", hint)
    }

    func update(titles: [String], selected: Int, canDuplicate: Bool) {
        if self.selected != selected || tabs.count != titles.count { revealSelection = true }
        self.selected = selected
        add.isEnabled = canDuplicate
        while tabs.count > titles.count { tabs.removeLast().removeFromSuperview() }
        while tabs.count < titles.count {
            let index = tabs.count
            let tab = Tab(frame: .zero)
            tab.choose.target = self
            tab.choose.action = #selector(selectTab)
            tab.choose.tag = index
            tab.close.run = { [weak self] _ in
                self?.onActivity?()
                self?.onClose?(index)
            }
            viewport.addSubview(tab)
            tabs.append(tab)
        }
        // Number identical filenames before the truncated text, keeping both
        // copies identifiable even at the narrowest window size.
        let counts = Dictionary(titles.map { ($0, 1) }, uniquingKeysWith: +)
        var seen: [String: Int] = [:]
        for (index, title) in titles.enumerated() {
            seen[title, default: 0] += 1
            let ordinal = counts[title] == 1 ? nil : seen[title]
            tabs[index].display(title, ordinal: ordinal, selected: selected == index)
        }
        needsLayout = true
    }

    @objc private func selectTab(_ button: NSButton) {
        onActivity?()
        if selected != button.tag || !add.isEnabled { onSelect?(button.tag) }
    }

    override func layout() {
        super.layout()
        backdrop.frame = bounds
        let leading: CGFloat = window?.styleMask.contains(.titled) == false ? 8 : 82
        let available = max(0, bounds.width - leading - 42)
        let count = CGFloat(tabs.count)
        let minimum: CGFloat = 120
        let overflow = count > 1 && count * (minimum + gap) - gap > available
        let arrow: CGFloat = overflow ? 24 : 0
        let width = max(0, available - 2 * arrow)
        // Fit a whole number of tabs so paging doesn't leave an orphaned
        // close button from the previous tab at the edge of the strip.
        let capacity = max(1, floor((width + gap) / (minimum + gap)))
        let visible = min(count, capacity)
        let preferred = tabs.count == 1 ? min(372, max(192, ceil(tabs[0].choose.intrinsicContentSize.width) + 64)) : 264
        let tabWidth = min(preferred, max(0, floor((width + gap) / max(1, visible)) - gap))
        let stride = tabWidth + gap
        let strip = NSRect(x: leading + arrow, y: bounds.midY - 14, width: max(0, visible * stride - gap), height: 28)
        if viewport.frame.size != strip.size { revealSelection = true }
        viewport.frame = strip
        left.isHidden = !overflow
        right.isHidden = !overflow
        left.frame = NSRect(x: leading, y: bounds.midY - 12, width: 24, height: 24)
        right.frame = NSRect(x: strip.maxX, y: bounds.midY - 12, width: 24, height: 24)
        add.frame = NSRect(x: strip.maxX + arrow + 5, y: bounds.midY - 14, width: 28, height: 28)
        separator.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)
        for (index, tab) in tabs.enumerated() {
            tab.frame = NSRect(x: CGFloat(index) * stride, y: 0, width: tabWidth, height: 28)
        }
        var offset = viewport.bounds.minX
        if revealSelection, tabs.indices.contains(selected), strip.width > 0 {
            let frame = tabs[selected].frame
            offset = min(frame.minX, max((offset / stride).rounded() * stride, frame.maxX - strip.width))
            revealSelection = false
        }
        scroll(to: offset)
    }

    private func scroll(to x: CGFloat) {
        let limit = max(0, (tabs.last?.frame.maxX ?? 0) - viewport.bounds.width)
        let offset = min(limit, max(0, x))
        viewport.setBoundsOrigin(NSPoint(x: offset, y: 0))
        left.isEnabled = offset > 0
        right.isEnabled = offset < limit
    }

    private func page(_ direction: CGFloat) {
        onActivity?()
        guard let first = tabs.first else { return }
        let stride = first.frame.width + gap
        let step = max(stride, viewport.bounds.width + gap - stride)
        scroll(to: (viewport.bounds.minX / stride).rounded() * stride + direction * step)
    }

    override func scrollWheel(with event: NSEvent) {
        onActivity?()
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        let delta = abs(dx) > abs(dy) ? dx : dy
        scroll(to: viewport.bounds.minX - delta * (event.hasPreciseScrollingDeltas ? 1 : 36))
    }

    // Route label and background gestures through one handler. Only the
    // individual action buttons consume clicks without dragging the window.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHiddenOrHasHiddenAncestor, frame.contains(point) else { return nil }
        let hit = super.hitTest(point)
        return hit is ActionButton ? hit : self
    }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func button(at point: NSPoint) -> ActionButton? {
        func contains(_ button: ActionButton) -> Bool {
            !button.isHidden && button.bounds.contains(button.convert(point, from: nil))
        }
        if contains(add) { return add }
        if contains(left) { return left }
        if contains(right) { return right }
        guard viewport.bounds.contains(viewport.convert(point, from: nil)) else { return nil }
        return tabs.first(where: { contains($0.close) })?.close
    }

    // The window routes these events before AppKit performs its title-bar
    // hit test. Track the button until release here too, otherwise the native
    // title bar can swallow the release even though the button was pressed.
    override func mouseDown(with event: NSEvent) {
        onActivity?()
        if let button = button(at: event.locationInWindow) {
            down = nil
            pressedButton = button
            if button.isEnabled { button.highlight(true) }
            return
        }
        down = event.clickCount == 1 ? event.locationInWindow : nil
        if event.clickCount == 2 { onDoubleClick?() }
    }
    override func mouseDragged(with event: NSEvent) {
        if let pressedButton {
            pressedButton.highlight(pressedButton.isEnabled && button(at: event.locationInWindow) === pressedButton)
            return
        }
        guard let down else { return }
        let point = event.locationInWindow
        guard hypot(point.x - down.x, point.y - down.y) > 3 else { return }
        self.down = nil
        if window?.styleMask.contains(.fullScreen) == false { window?.performDrag(with: event) }
    }
    override func mouseUp(with event: NSEvent) {
        if let pressed = pressedButton {
            pressedButton = nil
            pressed.highlight(false)
            if pressed.isEnabled && button(at: event.locationInWindow) === pressed {
                pressed.sendAction(pressed.action, to: pressed.target)
            }
            return
        }
        guard let down else { return }
        self.down = nil
        let point = viewport.convert(down, from: nil)
        guard viewport.bounds.contains(point),
              let tab = tabs.first(where: { $0.frame.contains(point) }),
              tab.frame.contains(viewport.convert(event.locationInWindow, from: nil)) else { return }
        selectTab(tab.choose)
    }

    private final class Tab: NSView {
        let choose = NSButton()
        let close = ActionButton("xmark", "关闭标签页", size: 10)
        private let icon = NSImageView()
        private var selected = false
        private var hovered = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.cornerRadius = 8
            layer?.cornerCurve = .continuous
            choose.isBordered = false
            choose.focusRingType = .none
            choose.alignment = .left
            choose.lineBreakMode = .byTruncatingMiddle
            icon.setAccessibilityElement(false)
            [icon, choose, close].forEach(addSubview)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow,
                .mouseEnteredAndExited], owner: self, userInfo: nil))
        }
        required init?(coder: NSCoder) { nil }

        func display(_ title: String, ordinal: Int?, selected: Bool) {
            self.selected = selected
            let name = ordinal.map { "\(title)（\($0)）" } ?? title
            let symbol = ordinal.map { "\($0).circle" } ?? "play.rectangle"
            var style = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            if selected {
                style = style.applying(.init(paletteColors: [.white, .controlAccentColor]))
            }
            icon.image = NSImage(systemSymbolName: symbol + (selected ? ".fill" : ""), accessibilityDescription: nil)?
                .withSymbolConfiguration(style)
            icon.contentTintColor = selected ? nil : .secondaryLabelColor
            choose.title = icon.image == nil ? name : title
            choose.font = .systemFont(ofSize: 12, weight: selected ? .semibold : .regular)
            choose.toolTip = name
            choose.setAccessibilityLabel(name)
            choose.setAccessibilitySelected(selected)
            close.setAccessibilityLabel("关闭标签页 \(name)")
            updateFill()
        }

        override func layout() {
            super.layout()
            icon.frame = NSRect(x: 9, y: 6, width: 16, height: 16)
            close.frame = NSRect(x: bounds.width - 25, y: 3, width: 22, height: 22)
            choose.frame = NSRect(x: 30, y: 4, width: max(0, bounds.width - 58), height: 20)
        }

        override func mouseEntered(with event: NSEvent) { hovered = true; updateFill() }
        override func mouseExited(with event: NSEvent) { hovered = false; updateFill() }
        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateFill()
        }
        private func updateFill() {
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let fill = selected ? NSColor.white.withAlphaComponent(dark ? 0.15 : 0.43)
                : NSColor.labelColor.withAlphaComponent(hovered ? 0.08 : 0)
            layer?.backgroundColor = fill.cgColor
        }
    }
}
