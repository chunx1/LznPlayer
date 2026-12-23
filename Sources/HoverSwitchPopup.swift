import AppKit

// AppKit dims the track in a nonactivating panel, even while its parent
// is active. Tint the track underneath the native switch and its thumb.
private final class PopupSwitch: NSSwitch {
    override var state: NSControl.StateValue { didSet { updateTint() } }
    override var isEnabled: Bool { didSet { updateTint() } }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTint()
    }

    private func updateTint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = isEnabled && state == .on ? NSColor.systemBlue.cgColor : nil
        }
    }
}

/// The bookmark fits inside the player. A control by the window's top edge
/// needs a nonactivating child panel so the same switch isn't clipped.
final class HoverSwitchPopup: NSView {
    let toggle: NSSwitch = PopupSwitch()
    private let caption = NSTextField(labelWithString: "")
    private let mask = CAShapeLayer()
    private var below = false
    private weak var panel: NSPanel?
    var canPresent: (() -> Bool)?
    var willPresent: (() -> Void)?
    private weak var anchor: NSButton?
    private var anchorArea: NSTrackingArea!
    private var overAnchor = false
    private var overPopup = false
    private var delayed: DispatchWorkItem?
    private let material = NSVisualEffectView()
    private let rim = CAShapeLayer()
    private var originalTip: String?
    // The button's hit box extends above the symbol. Let the tip reach
    // into that padding while keeping the entire button clickable.
    private let tipOverlap: CGFloat = 5

    init(anchor: NSButton, label: String, help: String, showLabel: Bool = false) {
        self.anchor = anchor
        super.init(frame: NSRect(x: 0, y: 0, width: showLabel ? 144 : 74, height: 50))
        isHidden = true
        wantsLayer = true
        material.frame = bounds
        material.material = .popover
        material.blendingMode = .withinWindow
        material.state = .active
        material.wantsLayer = true
        addSubview(material)

        mask.frame = material.bounds
        material.layer?.mask = mask
        rim.frame = material.bounds
        rim.lineWidth = 1
        material.layer?.addSublayer(rim)
        layer?.shadowOpacity = 0.34
        layer?.shadowRadius = 5
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        updateMaterial()

        toggle.controlSize = .small
        toggle.wantsLayer = true
        // Resolve the small control metrics before fitting the blue capsule.
        toggle.layoutSubtreeIfNeeded()
        toggle.sizeToFit()
        toggle.layer?.cornerRadius = toggle.bounds.height / 2
        toggle.setAccessibilityLabel(label)
        toggle.setAccessibilityHelp(help)
        caption.stringValue = label
        caption.font = .systemFont(ofSize: 12, weight: .medium)
        caption.alignment = .center
        caption.isHidden = !showLabel
        caption.setAccessibilityElement(false)
        addSubview(caption)
        addSubview(toggle)
        updateShape()

        let options: NSTrackingArea.Options = [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited]
        anchorArea = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        anchor.addTrackingArea(anchorArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeInActiveApp, .inVisibleRect, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        if panel == nil, convert(point, from: superview).y < tipOverlap { return nil }
        return super.hitTest(point)
    }
    override func mouseDown(with event: NSEvent) {} // Padding must not seek or drag the bar.

    func makeFloatingPanel() -> NSPanel {
        let host = NSPanel(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: true)
        host.becomesKeyOnlyIfNeeded = true
        host.animationBehavior = .none
        host.isOpaque = false
        host.backgroundColor = .clear
        host.hasShadow = true
        host.isReleasedWhenClosed = false
        host.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        host.contentView = self
        panel = host
        return host
    }

    private func updateShape() {
        let path = Self.outline(in: bounds.insetBy(dx: 0.5, dy: 0.5))
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height)
        let shape = below ? path.copy(using: &flip) : path
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.path = shape
        rim.path = shape
        layer?.shadowPath = shape
        CATransaction.commit()
        let middle: CGFloat = below ? 20 : 30
        let centerX = caption.isHidden ? bounds.midX : bounds.width - 34
        toggle.setFrameOrigin(NSPoint(x: centerX - toggle.bounds.midX, y: middle - toggle.bounds.midY))
        caption.frame = NSRect(x: 8, y: middle - 9, width: 78, height: 18)
    }

    private static func outline(in r: CGRect) -> CGPath {
        let p = CGMutablePath()
        let x = r.midX, base = r.minY + 10
        let a = r.minX, b = r.maxX, top = r.maxY, radius: CGFloat = 14
        p.move(to: CGPoint(x: x - 14, y: base))
        p.addCurve(to: CGPoint(x: x, y: r.minY), control1: CGPoint(x: x - 6, y: base),
                   control2: CGPoint(x: x - 4, y: r.minY))
        p.addCurve(to: CGPoint(x: x + 14, y: base), control1: CGPoint(x: x + 4, y: r.minY),
                   control2: CGPoint(x: x + 6, y: base))
        for (corner, next) in [(CGPoint(x: b, y: base), CGPoint(x: b, y: top)),
                               (CGPoint(x: b, y: top), CGPoint(x: a, y: top)),
                               (CGPoint(x: a, y: top), CGPoint(x: a, y: base)),
                               (CGPoint(x: a, y: base), CGPoint(x: x, y: base))] {
            p.addArc(tangent1End: corner, tangent2End: next, radius: radius)
        }
        p.closeSubpath()
        return p
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateMaterial()
    }

    private func updateMaterial() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        rim.fillColor = NSColor(white: dark ? 0.16 : 0.98, alpha: 0.84).cgColor
        rim.strokeColor = NSColor(white: dark ? 1 : 0, alpha: 0.2).cgColor
    }

    override func mouseEntered(with event: NSEvent) { hover(anchor: event.trackingArea === anchorArea, inside: true) }
    override func mouseExited(with event: NSEvent) { hover(anchor: event.trackingArea === anchorArea, inside: false) }

    func hover(anchor: Bool, inside: Bool) {
        if anchor { overAnchor = inside } else { overPopup = inside }
        delayed?.cancel()
        let show = overAnchor || overPopup
        guard isHidden == show else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if show { self.present() } else { self.dismiss() }
        }
        delayed = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (show ? 0.16 : 0.18), execute: work)
    }

    func place() {
        guard let anchor else { return }
        if let panel, let parent = anchor.window {
            let button = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            let screen = parent.screen?.visibleFrame ?? parent.frame
            let underneath = button.maxY + bounds.height > screen.maxY
            if below != underneath {
                below = underneath
                updateShape()
            }
            let x = max(screen.minX, min(button.midX - bounds.midX, screen.maxX - bounds.width))
            // A separate window must never intercept a click on the button.
            panel.setFrameOrigin(NSPoint(x: x, y: below ? button.minY - bounds.height : button.maxY))
            return
        }
        guard let superview else { return }
        let button = anchor.convert(anchor.bounds, to: superview)
        setFrameOrigin(NSPoint(x: button.midX - bounds.midX, y: button.maxY - tipOverlap))
    }

    func containsPointer(_ pointInWindow: NSPoint) -> Bool {
        !isHidden && bounds.contains(convert(pointInWindow, from: nil))
    }

    func present() {
        delayed?.cancel()
        guard isHidden, let anchor, !anchor.isHiddenOrHasHiddenAncestor,
              (superview != nil || panel != nil), canPresent?() != false else { return }
        willPresent?()
        originalTip = anchor.toolTip
        anchor.toolTip = nil
        place()
        isHidden = false
        if let panel, let parent = anchor.window, parent.isVisible {
            parent.addChildWindow(panel, ordered: .above)
            panel.orderFront(nil)
        }
        guard let layer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        // Grow out of the tip while keeping the hit target stationary.
        let pop = CAKeyframeAnimation(keyPath: "transform")
        pop.values = [CGFloat(0.76), 1.035, 1].map { scale in
            var t = CATransform3DMakeScale(scale, scale, 1)
            t.m41 = (0.5 - layer.anchorPoint.x) * bounds.width * (1 - scale)
            t.m42 = ((below ? 1 : 0) - layer.anchorPoint.y) * bounds.height * (1 - scale)
            return NSValue(caTransform3D: t)
        }
        pop.keyTimes = [0, 0.65, 1]
        pop.duration = 0.19
        pop.calculationMode = .cubic
        layer.add(pop, forKey: "switchPop")
    }

    func dismiss() {
        delayed?.cancel()
        delayed = nil
        overAnchor = false
        overPopup = false
        guard !isHidden else { return }
        isHidden = true
        if let panel {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        layer?.removeAnimation(forKey: "switchPop")
        if anchor?.toolTip == nil { anchor?.toolTip = originalTip }
        originalTip = nil
    }
}
