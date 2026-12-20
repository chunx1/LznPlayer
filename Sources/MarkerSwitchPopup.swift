import AppKit

/// A transient switch above the bookmark. Both tracking areas belong to the
/// same view so moving across their shared edge never closes the pop-up.
final class MarkerSwitchPopup: NSView {
    let toggle = NSSwitch()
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

    init(anchor: NSButton) {
        self.anchor = anchor
        super.init(frame: NSRect(x: 0, y: 0, width: 74, height: 50))
        isHidden = true
        wantsLayer = true
        material.frame = bounds
        material.material = .popover
        material.blendingMode = .withinWindow
        material.state = .active
        material.wantsLayer = true
        addSubview(material)

        // The 44 pt switch has equal 15 pt margins. Two mirrored curves
        // give the bottom of the keycap a soft point over the bookmark.
        let path = Self.outline(in: material.bounds.insetBy(dx: 0.5, dy: 0.5))
        let mask = CAShapeLayer()
        mask.path = path
        mask.frame = material.bounds
        material.layer?.mask = mask
        rim.frame = material.bounds
        rim.path = path
        rim.lineWidth = 1
        material.layer?.addSublayer(rim)
        layer?.shadowPath = path
        layer?.shadowOpacity = 0.34
        layer?.shadowRadius = 5
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        updateMaterial()

        toggle.controlSize = .small
        toggle.frame = NSRect(x: bounds.midX - 22, y: 18, width: 44, height: 24)
        toggle.setAccessibilityLabel("片段标记")
        toggle.setAccessibilityHelp("关闭后停止添加标记，隐藏进度条上的彩点和区间线，保留已有片段")
        addSubview(toggle)

        let options: NSTrackingArea.Options = [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited]
        anchorArea = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        anchor.addTrackingArea(anchorArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard convert(point, from: superview).y >= tipOverlap else { return nil }
        return super.hitTest(point)
    }
    override func mouseDown(with event: NSEvent) {} // Padding must not seek or drag the bar.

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
        guard let anchor, let superview else { return }
        let button = anchor.convert(anchor.bounds, to: superview)
        setFrameOrigin(NSPoint(x: button.midX - bounds.midX, y: button.maxY - tipOverlap))
    }

    func containsPointer(_ pointInWindow: NSPoint) -> Bool {
        !isHidden && bounds.contains(convert(pointInWindow, from: nil))
    }

    func present() {
        delayed?.cancel()
        guard isHidden, let anchor, !anchor.isHiddenOrHasHiddenAncestor,
              superview != nil, canPresent?() != false else { return }
        willPresent?()
        originalTip = anchor.toolTip
        anchor.toolTip = nil
        place()
        isHidden = false
        guard let layer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        // Grow out of the tip while keeping the hit target stationary.
        let pop = CAKeyframeAnimation(keyPath: "transform")
        pop.values = [CGFloat(0.76), 1.035, 1].map { scale in
            var t = CATransform3DMakeScale(scale, scale, 1)
            t.m41 = (0.5 - layer.anchorPoint.x) * bounds.width * (1 - scale)
            t.m42 = -layer.anchorPoint.y * bounds.height * (1 - scale)
            return NSValue(caTransform3D: t)
        }
        pop.keyTimes = [0, 0.65, 1]
        pop.duration = 0.19
        pop.calculationMode = .cubic
        layer.add(pop, forKey: "markerPop")
    }

    func dismiss() {
        delayed?.cancel()
        delayed = nil
        overAnchor = false
        overPopup = false
        guard !isHidden else { return }
        isHidden = true
        layer?.removeAnimation(forKey: "markerPop")
        if anchor?.toolTip == nil { anchor?.toolTip = originalTip }
        originalTip = nil
    }
}
