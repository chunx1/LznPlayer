import AppKit

let playerName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "LznPlayer"

func clockText(_ seconds: Double) -> String {
    let s = seconds.isFinite ? Int(min(max(0, seconds), 359_999_999)) : 0
    if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
    return String(format: "%02d:%02d", s / 60, s % 60)
}

func playerLabel(_ title: String, _ font: NSFont, color: NSColor = .labelColor) -> NSTextField {
    let label = NSTextField(labelWithString: title)
    label.font = font
    label.textColor = color
    label.alignment = .center
    label.lineBreakMode = .byTruncatingMiddle
    label.maximumNumberOfLines = 1
    return label
}

final class GlassPane: NSView {
    let body = NSView()
    private let glass: NSView

    init(radius: CGFloat) {
        if #available(macOS 26.0, *) {
            let effect = NSGlassEffectView()
            effect.cornerRadius = radius
            effect.contentView = body
            glass = effect
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.blendingMode = .withinWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = radius
            effect.layer?.masksToBounds = true
            effect.addSubview(body)
            glass = effect
        }
        super.init(frame: .zero)
        addSubview(glass)
        updateTint()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTint()
    }
    private func updateTint() {
        if #available(macOS 26.0, *), let effect = glass as? NSGlassEffectView {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            effect.tintColor = dark ? .black.withAlphaComponent(0.34) : .white.withAlphaComponent(0.4)
        }
    }

    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        glass.frame = bounds
        body.frame = bounds
    }
}

final class ActionButton: NSButton {
    var run: ((ActionButton) -> Void)?
    private var track: NSTrackingArea?
    private var previousIcon = ""
    private var hovered = false
    var highlightedAction = false { didSet { updateHighlight() } }
    var iconTint: NSColor = .labelColor { didSet { updateHighlight() } }

    init(_ icon: String, _ help: String, size: CGFloat = 15) {
        super.init(frame: .zero)
        isBordered = false
        focusRingType = .none
        setButtonType(.momentaryChange)
        title = ""
        font = .systemFont(ofSize: size, weight: .semibold)
        contentTintColor = .labelColor
        wantsLayer = true
        setIcon(icon, help)
        target = self
        action = #selector(pressed)
    }

    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { false }
    @objc private func pressed() { run?(self) }
    func setIcon(_ name: String, _ help: String) {
        guard previousIcon != name || toolTip != help else { return }
        previousIcon = name
        toolTip = help
        setAccessibilityLabel(help)
        guard !name.isEmpty else { return }
        let config = NSImage.SymbolConfiguration(pointSize: font!.pointSize, weight: .medium)
        image = NSImage(systemSymbolName: name, accessibilityDescription: help)?.withSymbolConfiguration(config)
        imagePosition = .imageOnly
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let track { removeTrackingArea(track) }
        let area = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect,
            .mouseEnteredAndExited], owner: self, userInfo: nil)
        addTrackingArea(area)
        track = area
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; updateHighlight() }
    override func mouseExited(with event: NSEvent) { hovered = false; updateHighlight() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateHighlight() }
    private func updateHighlight() {
        contentTintColor = highlightedAction ? .systemBlue : iconTint
        layer?.cornerRadius = min(16, bounds.height/2)
        layer?.backgroundColor = hovered && isEnabled ? NSColor.labelColor.withAlphaComponent(0.1).cgColor : nil
    }
}

final class TransportSlider: NSView {
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityValue() -> Any? { NSNumber(value: fraction * 100) }
    override func accessibilityMinValue() -> Any? { NSNumber(value: 0) }
    override func accessibilityMaxValue() -> Any? { NSNumber(value: 100) }
    override func accessibilityPerformIncrement() -> Bool { adjust(by: isVolume ? 0.05 : 0.01) }
    override func accessibilityPerformDecrement() -> Bool { adjust(by: isVolume ? -0.05 : -0.01) }
    private func adjust(by amount: Double) -> Bool {
        guard active else { return false }
        onChange?(min(1, max(0, fraction + amount)), true)
        return true
    }

    var fraction: Double = 0 { didSet { if oldValue != fraction { needsDisplay = true } } }
    var range: (Double?, Double?) = (nil,nil) { didSet { needsDisplay = true } }
    var markers: [(fraction: Double, color: MarkerColor)] = [] { didSet { needsDisplay = true } }
    var markedRanges: [(start: Double, end: Double, color: MarkerColor)] = [] { didSet { needsDisplay = true } }
    var active = true { didSet { if active != oldValue { needsDisplay = true } } }
    var onChange: ((Double, Bool) -> Void)?
    var onHover: ((Double?) -> Void)?
    var suppressesHover: ((NSPoint) -> Bool)?
    var isVolume = false
    var mediaDuration: Double = 0
    var mediaFPS: Double = 0
    private var fine = ThumbnailFineSeek()
    var isFineSeeking: Bool { fine.anchor != nil }
    private(set) var pointerFraction: Double?
    private(set) var dragging = false
    private var hovered = false
    private var track: NSTrackingArea?

    override func draw(_ dirtyRect: NSRect) {
        let h: CGFloat = (hovered || dragging) && active ? 6 : 4
        let rect = NSRect(x: 5, y: bounds.midY - h/2, width: max(0, bounds.width - 10), height: h)
        NSColor.labelColor.withAlphaComponent(active ? 0.22 : 0.11).setFill()
        NSBezierPath(roundedRect: rect, xRadius: h/2, yRadius: h/2).fill()
        guard active else { return }
        let progress = rect.width * min(1, max(0, fraction))
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: NSRect(x: rect.minX, y: rect.minY, width: progress, height: h),
                     xRadius: h/2, yRadius: h/2).fill()
        for marker in [range.0, range.1].compactMap({$0}) {
            NSColor.systemOrange.setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.minX + marker * rect.width - 1.5, y: rect.midY-7,
                                              width: 3, height: 14), xRadius: 1.5, yRadius: 1.5).fill()
        }
        // Draw behind the dots, above the rail, so overlapping clips keep
        // their endpoints visible and drags anywhere still scrub the video.
        let markerY = rect.midY + 8
        func markerX(_ position: Double) -> CGFloat {
            rect.minX + min(1, max(0, position)) * rect.width
        }
        for (start, end, tag) in markedRanges where start.isFinite && end.isFinite {
            let x = markerX(start), width = markerX(end) - x
            guard width > 0 else { continue }
            tag.color.setFill()
            NSRect(x: x, y: markerY - 1, width: width, height: 2).fill()
        }
        for (position, tag) in markers where position.isFinite {
            let dot = NSBezierPath(ovalIn: NSRect(x: markerX(position) - 3, y: markerY - 3, width: 6, height: 6))
            tag.color.setFill()
            dot.fill()
            NSColor.black.withAlphaComponent(0.35).setStroke()
            dot.lineWidth = 0.75
            dot.stroke()
        }
        if hovered || dragging || isVolume {
            NSColor.white.setFill()
            let thumb = NSBezierPath(ovalIn: NSRect(x: rect.minX + progress - 5, y: rect.midY - 5, width: 10, height: 10))
            thumb.fill()
            NSColor.black.withAlphaComponent(0.15).setStroke()
            thumb.lineWidth = 0.5
            thumb.stroke()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let track { removeTrackingArea(track) }
        let area = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect,
                .mouseEnteredAndExited, .mouseMoved], owner: self, userInfo: nil)
        addTrackingArea(area)
        track = area
    }
    private func value(_ event: NSEvent) -> Double {
        let x = convert(event.locationInWindow, from: nil).x
        let raw = min(1, max(0, (x-5) / max(1, bounds.width-10)))
        pointerFraction = raw
        return fine.fraction(raw, duration: mediaDuration, shift: !isVolume && event.modifierFlags.contains(.shift))
    }
    func resetHover() {
        fine = ThumbnailFineSeek()
        pointerFraction = nil
        onHover?(nil)
    }
    func cancelTracking() {
        dragging = false
        resetHover()
        needsDisplay = true
    }
    func modifiersChanged(_ flags: NSEvent.ModifierFlags) {
        guard active, !isVolume, hovered || dragging, let raw = pointerFraction else { return }
        let shift = flags.contains(.shift)
        guard shift != isFineSeeking else { return }
        let target = fine.fraction(raw, duration: mediaDuration, shift: shift)
        // Switching between fine and normal mode can change the target
        // without any mouse movement. A hover alone must never seek.
        if dragging { updateDrag(target) }
        else { onHover?(target) }
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
        // AppKit can send tracking events to the rail underneath the switch.
        if suppressesHover?(event.locationInWindow) == true {
            if hovered { mouseExited(with: event) }
            return
        }
        if !hovered { hovered = true; needsDisplay = true }
        if active { onHover?(value(event)) }
    }
    override func mouseExited(with event: NSEvent) {
        hovered = false
        if !dragging { resetHover() }
        needsDisplay = true
    }
    override func mouseDown(with event: NSEvent) {
        guard active else { return }
        dragging = true
        mouseDragged(with: event)
    }
    override func mouseDragged(with event: NSEvent) {
        guard dragging else { return }
        updateDrag(value(event))
    }
    private func updateDrag(_ target: Double) {
        fraction = target
        onHover?(target)
        onChange?(target, false)
    }
    override func mouseUp(with event: NSEvent) {
        guard dragging else { return }
        dragging = false
        let target = value(event)
        fraction = target
        onChange?(target, true)
        hovered = bounds.contains(convert(event.locationInWindow, from: nil))
        if hovered { onHover?(target) } else { resetHover() }
        needsDisplay = true
    }
}

final class Controls: NSView {
    let elapsed = playerLabel("00:00", .monospacedDigitSystemFont(ofSize: 12, weight: .medium), color: .labelColor)
    let total = playerLabel("00:00", .monospacedDigitSystemFont(ofSize: 12, weight: .medium), color: .labelColor)
    let seek = TransportSlider()
    let volume = TransportSlider()
    let speaker = ActionButton("speaker.wave.3.fill", "静音  M")
    let rotate = ActionButton("rotate.right", "顺时针旋转 90°", size: 16)
    let autoNext = ActionButton("play.square.stack", "自动播放下一项", size: 16)
    let previous = ActionButton("backward.end.fill", "上一个  Page Up", size: 16)
    let play = ActionButton("play.fill", "播放  空格", size: 23)
    let next = ActionButton("forward.end.fill", "下一个  Page Down", size: 16)
    let repeatButton = ActionButton("repeat", "循环播放", size: 16)
    let marker = ActionButton("bookmark.fill", "添加标记  B，右键选择颜色", size: 16)
    let markerPopup: HoverSwitchPopup
    var markerSwitch: NSSwitch { markerPopup.toggle }
    var markerColor: MarkerColor = .red {
        didSet { updateMarkerColor() }
    }
    let speed = ActionButton("", "播放速度  X / Z / C", size: 13)
    let captions = ActionButton("captions.bubble", "字幕与音轨", size: 17)
    let list = ActionButton("list.bullet", "播放列表  F6", size: 16)
    let fullscreen = ActionButton("arrow.up.left.and.arrow.down.right", "进入全屏  回车", size: 15)
    let open = ActionButton("folder", "打开文件  ⌘O", size: 16)
    let pane = GlassPane(radius: 27)
    private let grip = NSBox()
    private var grab: (start: NSPoint, origin: NSPoint)?
    private var moving = false
    var returnProgress: CGFloat?
    var isRepositioning: Bool { grab != nil || returnProgress != nil }
    var onReposition: ((NSPoint?) -> Void)?

    override init(frame: NSRect) {
        markerPopup = HoverSwitchPopup(anchor: marker, label: "片段标记",
                                       help: "关闭后停止添加标记，隐藏进度条上的彩点和区间线，保留已有片段")
        super.init(frame: frame)
        addSubview(pane)
        elapsed.lineBreakMode = .byClipping
        total.lineBreakMode = .byClipping
        elapsed.alignment = .left
        total.alignment = .right
        volume.setAccessibilityLabel("音量")
        seek.setAccessibilityLabel("播放进度")
        volume.isVolume = true
        volume.fraction = 0.8
        seek.active = false
        updateMarkerColor()
        markerPopup.canPresent = { [weak self] in
            guard let self else { return false }
            return !self.isRepositioning && !self.seek.dragging && !self.volume.dragging
        }
        seek.suppressesHover = { [weak markerPopup] point in markerPopup?.containsPointer(point) == true }
        speed.title = "1.0×"
        grip.boxType = .custom
        grip.borderWidth = 0
        grip.cornerRadius = 1.5
        grip.fillColor = NSColor.labelColor.withAlphaComponent(0.33)
        grip.setAccessibilityElement(false)
        pane.body.addSubview(grip)
        setAccessibilityHelp("拖动空白处或时间移动控制栏，双击恢复底部居中")
        [elapsed, total, seek, volume, speaker, rotate, autoNext, previous, play, next, repeatButton,
         marker, speed, captions, list, fullscreen, open]
            .forEach { pane.body.addSubview($0) }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func updateMarkerColor() {
        marker.iconTint = markerColor.color
        marker.setAccessibilityLabel("添加\(markerColor.title)标记")
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Keep clicks and scrubbing inside their native controls. Time labels and
    // the glass background share one drag surface, including on macOS 26.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        var view: NSView? = hit
        while let child = view, child !== self {
            if child is NSButton || child is TransportSlider { return hit }
            view = child.superview
        }
        return self
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        // Only show the open hand in the free parts of each row.
        let items = pane.body.subviews.filter { !$0.isHidden && ($0 is NSButton || $0 is TransportSlider) }
            .map(\.frame).sorted { $0.minX < $1.minX }
        let edges = ([bounds.minY, bounds.maxY] + items.flatMap { [$0.minY, $0.maxY] }).sorted()
        for (lo, hi) in zip(edges, edges.dropFirst()) where hi > lo {
            var left = bounds.minX
            func gap(to right: CGFloat) {
                guard right > left else { return }
                addCursorRect(NSRect(x: left, y: lo, width: right - left, height: hi - lo), cursor: .openHand)
            }
            for rect in items where rect.maxY > lo && rect.minY < hi {
                gap(to: rect.minX)
                left = max(left, rect.maxX)
            }
            gap(to: bounds.maxX)
        }
    }

    override func mouseDown(with event: NSEvent) {
        endRepositioning()
        markerPopup.dismiss()
        seek.resetHover()
        if event.clickCount == 2 { onReposition?(nil); return }
        if returnProgress != nil { onReposition?(frame.origin) }
        grab = (event.locationInWindow, frame.origin)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let grab else { return }
        let dx = event.locationInWindow.x - grab.start.x
        let dy = event.locationInWindow.y - grab.start.y
        if !moving {
            guard hypot(dx, dy) >= 3 else { return }
            moving = true
            NSCursor.closedHand.push()
        }
        onReposition?(NSPoint(x: grab.origin.x + dx, y: grab.origin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        if moving { mouseDragged(with: event) }
        endRepositioning()
    }

    func endRepositioning() {
        if moving { NSCursor.pop() }
        moving = false
        grab = nil
    }

    override func layout() {
        super.layout()
        pane.frame = bounds
        let w = bounds.width
        grip.frame = NSRect(x: round(w / 2) - 15, y: 4, width: 30, height: 3)
        let digits = max(elapsed.stringValue.count, total.stringValue.count)
        let ticks: CGFloat = digits <= 5 ? 50 : (digits <= 8 ? 72 : 88)
        elapsed.frame = NSRect(x: 22, y: 47, width: ticks, height: 21)
        total.frame = NSRect(x: w - ticks - 22, y: 47, width: ticks, height: 21)
        seek.frame = NSRect(x: 21 + ticks, y: 48, width: max(0, w - 42 - ticks * 2), height: 24)
        let narrow = w < 450
        let buttonWidth: CGFloat = narrow ? 30 : 34
        func place(_ button: NSView, _ center: CGFloat, _ width: CGFloat? = nil) {
            let width = width ?? buttonWidth
            button.frame = NSRect(x: center - width/2, y: 10, width: width, height: 34)
        }
        defer {
            if !markerPopup.isHidden { markerPopup.place() }
            window?.invalidateCursorRects(for: self)
        }
        open.isHidden = w < 530
        speed.isHidden = w < 490
        volume.isHidden = w < 390
        captions.isHidden = w < 390
        if w < 390 {
            // Keep the marker beside the repeat button even on portrait videos.
            let buttons = [speaker, rotate, autoNext, previous, play, next, repeatButton, marker, list, fullscreen]
            let inset = min(26, w * 0.07)
            let step = (w - 2 * inset) / CGFloat(buttons.count - 1)
            for (index, button) in buttons.enumerated() {
                place(button, round(inset + CGFloat(index) * step), min(34, floor(step)))
            }
            return
        }
        let trailing = w - (narrow ? 24 : 31)
        let spacing: CGFloat = narrow ? 30 : 35
        let markerX = speed.isHidden ? trailing - 3 * spacing : w - 186
        let audioX: CGFloat = open.isHidden ? 30 : 72
        // Reserve the speaker and rotation slots plus a usable volume slider.
        // The remaining span fits five gaps from auto-next through the marker.
        let available = markerX - audioX - 2 * spacing - 32
        let delta = min(narrow ? 32 : (w < 560 ? 36 : 44), floor(available / 5))
        let mid = min(round(w/2), markerX - min(delta, 36) - 2 * delta)
        let rotateX = mid - delta * 2 - spacing
        place(open, 32)
        place(speaker, audioX)
        volume.frame = NSRect(x: audioX + buttonWidth / 2, y: 14,
                              width: min(92, rotateX - audioX - buttonWidth), height: 26)
        place(rotate, rotateX)
        place(autoNext, mid - delta * 2)
        place(previous, mid - delta)
        place(play, mid, min(buttonWidth + 4, 2 * delta - buttonWidth))
        place(next, mid + delta)
        place(repeatButton, mid + delta * 2)
        place(marker, markerX)
        place(speed, w - 145, 48)
        place(captions, trailing - 2 * spacing)
        place(list, trailing - spacing)
        place(fullscreen, trailing)
    }
}

final class Welcome: NSView {
    let mark = NSImageView()
    let title = playerLabel(playerName, .systemFont(ofSize: 31, weight: .bold))
    let hint = playerLabel("拖入视频、音频或文件夹", .systemFont(ofSize: 13), color: .secondaryLabelColor)
    let open = NSButton(title: "打开文件", target: nil, action: nil)
    let recent = ActionButton("clock.arrow.circlepath", "最近播放", size: 16)
    let defaultPlayer = NSButton(title: "设置默认播放器…", target: nil, action: nil)
    var onOpen: (() -> Void)?
    var onDefaultPlayer: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        mark.image = NSImage(named: "Mark")
        mark.imageScaling = .scaleProportionallyUpOrDown
        open.bezelStyle = .rounded
        open.controlSize = .large
        open.bezelColor = .systemBlue
        open.contentTintColor = .white
        open.font = .systemFont(ofSize: 14, weight: .semibold)
        open.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        open.imagePosition = .imageLeading
        open.toolTip = "打开文件或文件夹  ⌘O"
        open.target = self
        open.action = #selector(choose)
        defaultPlayer.isBordered = false
        defaultPlayer.font = .systemFont(ofSize: 13)
        defaultPlayer.contentTintColor = .linkColor
        defaultPlayer.toolTip = "查看或更改视频和音频的默认打开方式  ⌥⌘,"
        defaultPlayer.target = self
        defaultPlayer.action = #selector(configureDefaultPlayer)
        [mark, title, hint, open, recent, defaultPlayer].forEach { addSubview($0) }
    }

    required init?(coder: NSCoder) { fatalError() }
    @objc private func choose() { onOpen?() }
    @objc private func configureDefaultPlayer() { onDefaultPlayer?() }
    override func layout() {
        super.layout()
        let compact = bounds.height < 288
        let logo: CGFloat = compact ? max(36, min(76, bounds.height - 173)) : 92
        let x = round(bounds.midX), y = round(bounds.midY + (compact ? (105 - logo) / 2 : 15))
        let buttonY = y - (compact ? 100 : 118)
        mark.frame = NSRect(x: x - logo/2, y: y+22, width: logo, height: logo)
        title.frame = NSRect(x: 0, y: y-29, width: bounds.width, height: 40)
        hint.frame = NSRect(x: 0, y: y-54, width: bounds.width, height: 20)
        open.frame = NSRect(x: x - (recent.isHidden ? 70 : 91), y: buttonY, width: 140, height: 43)
        recent.frame = NSRect(x: x+54, y: buttonY+6, width: 32, height: 32)
        defaultPlayer.frame = NSRect(x: x - 70, y: buttonY - (compact ? 27 : 33), width: 140, height: 26)
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit is NSButton ? hit : nil
    }
}

final class Backdrop: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let wash = NSGradient(colors: [NSColor.systemBlue.withAlphaComponent(dark ? 0.14 : 0.10),
                                       NSColor.systemIndigo.withAlphaComponent(0.04),
                                       NSColor.systemBlue.withAlphaComponent(0)])!
        wash.draw(in: bounds, relativeCenterPosition: NSPoint(x: 0, y: 0.30))
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
