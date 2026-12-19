import AppKit

/// Brief feedback for explicit play/pause actions. The video's own controls
/// and click gestures must still receive events during the animation.
final class PlaybackIndicator: NSView {
    private let badge = CAShapeLayer()
    private var dismissal: DispatchWorkItem?
    private(set) var paused = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        badge.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        badge.fillColor = NSColor.white.cgColor
        badge.opacity = 0
        layer?.addSublayer(badge)
        setAccessibilityElement(false)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func frameRateRange(maximumFramesPerSecond fps: Int) -> CAFrameRateRange {
        let maximum = Float(fps > 0 ? fps : 60)
        return CAFrameRateRange(minimum: min(60, maximum), maximum: maximum, preferred: maximum)
    }

    override func layout() {
        super.layout()
        let side = min(bounds.width, bounds.height)
        let path = CGMutablePath()
        if paused {
            for x in [0.345, 0.545] {
                let bar = CGRect(x: side * x, y: side * 0.32, width: side * 0.11, height: side * 0.36)
                path.addRoundedRect(in: bar, cornerWidth: 0.8, cornerHeight: 0.8)
            }
        } else {
            // Optically center the triangle by its visual weight.
            path.move(to: CGPoint(x: side * 0.38, y: side * 0.29))
            path.addLine(to: CGPoint(x: side * 0.72, y: side * 0.50))
            path.addLine(to: CGPoint(x: side * 0.38, y: side * 0.71))
            path.closeSubpath()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        badge.frame = bounds
        badge.cornerRadius = side / 2
        badge.contentsScale = window?.backingScaleFactor ?? 2
        badge.path = path
        CATransaction.commit()
    }

    func show(paused: Bool) {
        dismissal?.cancel()
        self.paused = paused
        isHidden = false
        needsLayout = true
        layoutSubtreeIfNeeded()

        // Read the window's current display on every toggle. A short Core
        // Animation request needs no persistent frame timer when paused.
        let screen = window?.screen ?? NSScreen.main
        let rate = Self.frameRateRange(maximumFramesPerSecond: screen?.maximumFramesPerSecond ?? 60)
        let pulse = CAAnimationGroup()
        pulse.preferredFrameRateRange = rate
        pulse.duration = 0.52
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.preferredFrameRateRange = rate
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, 0.20, 1]
        fade.duration = pulse.duration
        pulse.animations = [fade]
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let zoom = CABasicAnimation(keyPath: "transform.scale")
            zoom.preferredFrameRateRange = rate
            zoom.fromValue = 0.82
            zoom.toValue = 1.35
            zoom.timingFunction = CAMediaTimingFunction(name: .easeOut)
            zoom.duration = pulse.duration
            pulse.animations?.append(zoom)
        }
        badge.add(pulse, forKey: "playback")
        let work = DispatchWorkItem { [weak self] in self?.hideIndicator() }
        dismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + pulse.duration, execute: work)
    }

    func hideIndicator() {
        dismissal?.cancel()
        dismissal = nil
        badge.removeAnimation(forKey: "playback")
        isHidden = true
    }
}
