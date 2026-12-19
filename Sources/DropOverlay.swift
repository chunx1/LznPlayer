import AppKit

/// Temporary feedback for a Finder drag. It never intercepts pointer events.
final class DropOverlay: NSView {
    private final class Choice: NSView {
        let symbol = NSImageView()
        let label = playerLabel("", .systemFont(ofSize: 19, weight: .semibold))
        private let badge = NSView()

        init() {
            super.init(frame: .zero)
            badge.wantsLayer = true
            badge.layer?.cornerCurve = .continuous
            addSubview(badge)
            badge.addSubview(symbol)
            addSubview(label)
            symbol.imageScaling = .scaleProportionallyUpOrDown
        }
        required init?(coder: NSCoder) { nil }
        func display(_ title: String, symbol name: String, selected: Bool) {
            label.stringValue = title
            label.textColor = .white
            symbol.image = NSImage(systemSymbolName: name, accessibilityDescription: title)?
                .withSymbolConfiguration(.init(pointSize: 32, weight: .semibold))
            symbol.contentTintColor = .white
            badge.layer?.backgroundColor = (selected ? NSColor.systemBlue : .white.withAlphaComponent(0.16)).cgColor
            alphaValue = selected ? 1 : 0.68
        }
        override func layout() {
            super.layout()
            let compact = bounds.height < 80
            let side = compact ? 34 : min(70, bounds.height - 44)
            label.font = .systemFont(ofSize: compact ? 15 : 19, weight: .semibold)
            if compact {
                let width = min(label.intrinsicContentSize.width + 4, bounds.width - side - 10)
                let left = (bounds.width - width - side - 10) / 2
                badge.frame = NSRect(x: left, y: bounds.midY - side/2, width: side, height: side).integral
                label.frame = NSRect(x: badge.frame.maxX + 10, y: bounds.midY - 10, width: width, height: 20).integral
            } else {
                badge.frame = NSRect(x: (bounds.width - side)/2, y: bounds.height - side, width: side, height: side).integral
                label.frame = NSRect(x: 0, y: 3, width: bounds.width, height: 27)
            }
            badge.layer?.cornerRadius = side * 0.32
            symbol.frame = badge.bounds.insetBy(dx: side * 0.23, dy: side * 0.23)
        }
    }

    private let top = Choice()
    private let bottom = Choice()
    private let active = NSView()
    private let divider = NSView()
    private let blur = NSVisualEffectView()
    private var selection: DropTarget?

    override init(frame: NSRect) {
        super.init(frame: frame)
        blur.blendingMode = .withinWindow
        blur.material = .hudWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: .darkAqua)
        active.wantsLayer = true
        active.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.075).cgColor
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.20).cgColor
        [blur, active, divider, top, bottom].forEach(addSubview)
        isHidden = true
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func display(_ choice: DropTarget?) {
        guard selection != choice else { return }
        selection = choice
        isHidden = choice == nil
        guard let choice else { return }
        let sub = choice == .subtitle
        top.display(sub ? "载入字幕" : "直接播放", symbol: sub ? "captions.bubble.fill" : "play.fill",
                    selected: choice != .append)
        bottom.display("添加到播放列表", symbol: "text.badge.plus", selected: choice == .append)
        bottom.isHidden = sub
        active.isHidden = sub
        divider.isHidden = sub
        needsLayout = true
    }

    override func layout() {
        super.layout()
        blur.frame = bounds
        let half = bounds.height / 2
        let w = min(280, bounds.width)
        let h = min(114, half - 18)
        let offset = min(108, half/2)
        let x = (bounds.width - w) / 2
        top.frame = NSRect(x: x, y: half - h/2 + (selection == .subtitle ? 0 : offset), width: w, height: h).integral
        bottom.frame = NSRect(x: x, y: half - h/2 - offset, width: w, height: h).integral
        active.frame = NSRect(x: 0, y: selection == .play ? half : 0, width: bounds.width, height: half)
        divider.frame = NSRect(x: x, y: round(half), width: w, height: 1)
    }
}
