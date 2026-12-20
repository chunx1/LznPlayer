import AppKit

final class PlayerWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    // Keep open settings above a pinned player, including when Escape or
    // picture-in-picture changes the level without going through the menu.
    override var level: NSWindow.Level {
        didSet {
            guard oldValue != level else { return }
            for panel in NSApp.windows where panel.windowController is PreferencesController
                || panel.windowController is AdvancedPanel {
                panel.level = settingsLevel
            }
        }
    }
    private var settingsLevel: NSWindow.Level {
        level == .floating ? NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1) : .normal
    }
    static func prepareSettingsWindow(_ panel: NSWindow?) {
        let player = NSApp.windows.first { $0 is PlayerWindow } as? PlayerWindow
        panel?.level = player?.settingsLevel ?? .normal
    }
    var keyHandler: ((NSEvent) -> Bool)?
    var flagsChanged: ((NSEvent.ModifierFlags) -> Void)?
    var pointerMoved: ((NSPoint) -> Void)?
    private(set) var resizeDrag: VideoResizeDrag?

    override func sendEvent(_ event: NSEvent) {
        // Observe the native resize without consuming clicks, window moves
        // or drags on the controls.
        if event.type == .leftMouseDown {
            resizeDrag = VideoResizeDrag(frame: frame, point: event.locationInWindow)
        } else if (event.type == .leftMouseDragged || event.type == .leftMouseUp), resizeDrag != nil {
            resizeDrag?.pointer = convertPoint(toScreen: event.locationInWindow)
        }
        defer { if event.type == .leftMouseUp { resizeDrag = nil } }
        if attachedSheet == nil {
            if event.type == .flagsChanged { flagsChanged?(event.modifierFlags) }
            if event.type == .keyDown && !(firstResponder is NSTextView) && keyHandler?(event) == true { return }
            switch event.type {
            case .mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown, .otherMouseDown:
                pointerMoved?(event.locationInWindow)
            default: break
            }
            if routeTabEvent(event) { return }
        }
        super.sendEvent(event)
    }

    // In a full-size content view AppKit can otherwise turn the top half of
    // an overlaid tab into a title-bar drag or the system's double-click zoom.
    private func routeTabEvent(_ event: NSEvent) -> Bool {
        guard let surface = contentView as? PlayerSurface else { return false }
        let tabs = surface.tabBar
        if event.type == .leftMouseUp && tabs.trackingClick { tabs.mouseUp(with: event); return true }
        if event.type == .leftMouseDragged && tabs.trackingClick { tabs.mouseDragged(with: event); return true }
        guard event.type == .leftMouseDown, !tabs.isHidden, !surface.miniMode else { return false }
        let point = surface.convert(event.locationInWindow, from: nil)
        guard tabs.frame.contains(point) else { return false }
        for type: ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = standardWindowButton(type), !button.isHiddenOrHasHiddenAncestor,
               button.bounds.insetBy(dx: -2, dy: -2).contains(button.convert(event.locationInWindow, from: nil)) {
                return false
            }
        }
        if !isKeyWindow && isVisible { makeKey() }
        tabs.mouseDown(with: event)
        return true
    }
}

final class PlayerSurface: NSView {
    let engine = MotVideoView(frame: .zero)
    let backdrop = Backdrop()
    let welcome = Welcome()
    let controls = Controls()
    let mini = MiniControls(frame: .zero)
    var miniMode = false { didSet { if miniMode { showTabs(false) }; needsLayout = true } }
    var controlsVisible: Bool { miniMode ? !mini.isHidden : !controls.isHidden }
    let playlist = PlaylistPanel(frame: .zero)
    let sidebar = NSVisualEffectView()
    private let sideBorder = NSBox()
    var sidebarWidth: CGFloat { sidebar.isHidden ? 0 : PlaylistGeometry.sidebarWidth(in: bounds.width) }
    var videoBounds: NSRect { NSRect(x: 0, y: 0, width: bounds.width - sidebarWidth, height: bounds.height) }
    let filename = GlassPane(radius: 16)
    let filenameText = playerLabel("", .systemFont(ofSize: 13, weight: .medium))
    let tabBar = VideoTabBar(frame: .zero)
    let toast = GlassPane(radius: 17)
    let toastText = playerLabel("", .systemFont(ofSize: 14, weight: .medium))
    let preview = TimelinePreview(frame: .zero)
    let playbackIndicator = PlaybackIndicator(frame: .zero)
    let info = GlassPane(radius: 17)
    let details = PlaybackReadout(frame: .zero)
    let song = playerLabel("", .systemFont(ofSize: 19, weight: .semibold))
    let music = NSImageView()
    let dropOverlay = DropOverlay(frame: .zero)
    private var incoming: [URL] = []
    private var previewFraction: Double?
    private(set) var controlPosition: CGPoint?
    private var controlReturn: (link: CADisplayLink, start: CFTimeInterval, duration: CFTimeInterval)?
    private var toastWork: DispatchWorkItem?
    private var down: NSPoint?
    private var click: DispatchWorkItem?
    var onButton: ((MouseInput, NSEvent) -> Void)?
    var onScroll: ((NSEvent) -> Void)?
    var onDrop: (([URL], DropTarget) -> Void)?
    var onMagnify: ((NSEvent) -> Void)?
    var audioOnly = false { didSet { updateVisibility() } }
    var playingFile = false {
        didSet {
            playbackIndicator.hideIndicator()
            updateVisibility()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.state = .followsWindowActiveState
        sidebar.addSubview(playlist)
        sideBorder.boxType = .separator
        sidebar.addSubview(sideBorder)
        filename.body.addSubview(filenameText)
        toast.body.addSubview(toastText)
        info.body.addSubview(details)
        controls.onReposition = { [weak self] origin in self?.moveControls(to: origin) }
        controls.markerPopup.willPresent = { [weak self] in
            self?.controls.seek.resetHover()
            self?.hidePreview()
        }
        details.rowCountChanged = { [weak self] in self?.needsLayout = true }
        music.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
        music.contentTintColor = .systemBlue
        music.imageScaling = .scaleProportionallyUpOrDown
        [engine, backdrop, welcome, music, song, filename, info, controls, mini, playbackIndicator,
         preview, toast, controls.markerPopup, tabBar, sidebar, dropOverlay].forEach { addSubview($0) }
        [toast, preview, info, tabBar, sidebar].forEach { $0.isHidden = true }
        registerForDraggedTypes([.fileURL])
        updateVisibility()
    }

    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    func displayControls(_ visible: Bool) {
        controls.isHidden = !visible || miniMode
        mini.isHidden = !visible || !miniMode
        updateFilename()
        if !visible || miniMode {
            if controlReturn != nil { finishControlReturn() }
            controls.markerPopup.dismiss()
            controls.endRepositioning()
            controls.seek.resetHover()
            hidePreview()
        }
    }

    func moveControls(to origin: NSPoint?) {
        let layout = ControlBarLayout(video: videoBounds)
        if let origin {
            cancelControlReturn()
            controlPosition = layout.position(for: origin, previous: controlPosition)
        } else {
            guard controlReturn == nil else { return }
            controls.markerPopup.dismiss()
            controls.seek.resetHover()
            let home = layout.frame(at: nil)
            let distance = hypot(controls.frame.minX - home.minX, controls.frame.minY - home.minY)
            if controlPosition != nil, distance > 1, !controls.isHidden,
               !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
               let screen = window?.screen ?? NSScreen.main {
                let link = screen.displayLink(target: self, selector: #selector(stepControlReturn(_:)))
                link.preferredFrameRateRange = PlaybackIndicator.frameRateRange(maximumFramesPerSecond: screen.maximumFramesPerSecond)
                let duration = min(0.43, 0.16 + sqrt(distance) * 0.01)
                controlReturn = (link, CACurrentMediaTime(), duration)
                controls.returnProgress = 0
                link.add(to: .main, forMode: .common)
                return
            }
            controlPosition = nil
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    private func cancelControlReturn() {
        controlReturn?.link.invalidate()
        controlReturn = nil
        controls.returnProgress = nil
    }

    private func finishControlReturn() {
        cancelControlReturn()
        controlPosition = nil
        needsLayout = true
    }

    @objc private func stepControlReturn(_ link: CADisplayLink) {
        guard let motion = controlReturn, motion.link === link else { return }
        if controls.seek.dragging || controls.volume.dragging {
            moveControls(to: controls.frame.origin)
            return
        }
        let t = max(0, (link.targetTimestamp - motion.start) / motion.duration)
        if t >= 1 {
            finishControlReturn()
        } else {
            // Start at rest, reach peak speed one third of the way in and coast to a stop.
            controls.returnProgress = t * t * (6 - 8 * t + 3 * t * t)
        }
        // Move the actual view so hit testing follows the visible controls.
        layoutControls()
    }

    func showTabs(_ visible: Bool) {
        let hidden = !visible || miniMode
        guard tabBar.isHidden != hidden, !hidden || !tabBar.trackingClick else { return }
        tabBar.isHidden = hidden
        updateFilename()
        needsLayout = true
    }

    private func updateFilename() {
        filename.isHidden = !tabBar.isHidden || !controlsVisible || audioOnly || !info.isHidden || miniMode
    }

    private func updateVisibility() {
        backdrop.isHidden = playingFile && !audioOnly
        welcome.isHidden = playingFile
        music.isHidden = !playingFile || !audioOnly
        song.isHidden = music.isHidden
        displayControls(playingFile)
        if !playingFile { info.isHidden = true }
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        let panelW = sidebarWidth
        let available = videoBounds.width
        let mid = round(available/2)
        engine.frame = videoBounds
        let diameter = min(76, max(44, round(min(available, h) * 0.095)))
        playbackIndicator.frame = NSRect(x: videoBounds.midX - diameter / 2, y: videoBounds.midY - diameter / 2,
                                         width: diameter, height: diameter)
        tabBar.frame = NSRect(x: 0, y: h - VideoTabBar.barHeight, width: available, height: VideoTabBar.barHeight)
        backdrop.frame = videoBounds
        welcome.frame = NSRect(x: 0, y: (h-252)/2, width: available, height: 252)
        music.frame = NSRect(x: mid - 36, y: h/2 + 14, width: 72, height: 72)
        song.frame = NSRect(x: 32, y: h/2 - 31, width: available - 64, height: 26)
        mini.frame = NSRect(x: mid - 69, y: 12, width: 138, height: 42)
        if panelW > 0 {
            sidebar.frame = NSRect(x: w - panelW, y: 0, width: panelW, height: h)
            playlist.frame = sidebar.bounds
            sideBorder.frame = NSRect(x: 0, y: 0, width: 1, height: h)
        }
        let fileWidth = min(max(32, available - 176), filenameText.intrinsicContentSize.width + 34)
        filename.frame = NSRect(x: mid - fileWidth/2, y: h - TimelinePreviewLayout.titleInset, width: fileWidth, height: 32).integral
        filenameText.frame = filename.bounds.insetBy(dx: 12, dy: 7)
        dropOverlay.frame = videoBounds
        layoutControls()
    }

    private func layoutControls() {
        let available = videoBounds.width, mid = round(available / 2), h = bounds.height
        controls.frame = ControlBarLayout(video: videoBounds).frame(at: controlPosition, returnProgress: controls.returnProgress ?? 0)
        if !controls.markerPopup.isHidden { controls.markerPopup.place() }
        let toastWidth = min(max(0, available - 28), max(72, toastText.intrinsicContentSize.width + 34))
        var toastX = mid - toastWidth / 2
        if !info.isHidden && available >= 18 + 356 + 24 + toastWidth {
            toastX = max(toastX, 18 + 356 + 12)
        }
        var message = NSRect(x: toastX, y: miniMode ? h - 50 : h - 94, width: toastWidth, height: 36).integral
        let controlArea = controls.markerPopup.isHidden ? controls.frame : controls.frame.union(controls.markerPopup.frame)
        if !controls.isHidden && message.intersects(controlArea.insetBy(dx: -6, dy: -6)) {
            let above = controlArea.maxY + 6
            message.origin.y = above + message.height <= h - 46 ? above : controls.frame.minY - message.height - 6
            if message.minY < 0 { message.origin.y = min(above, h - message.height - 4) }
        }
        toast.frame = message
        toastText.frame = toast.bounds.insetBy(dx: 12, dy: 8)
        var obstacles = [controls.frame]
        if !toast.isHidden { obstacles.append(message) }
        info.frame = ControlBarLayout.readout(in: videoBounds, height: details.idealHeight, obstacles: obstacles)
        details.frame = info.bounds
        layoutPreview()
    }
    private func layoutPreview() {
        guard let value = previewFraction else { return }
        controls.layoutSubtreeIfNeeded()
        let slider = controls.seek
        let x = slider.convert(NSPoint(x: 5 + value * (slider.bounds.width - 10), y: 0), to: self).x
        let inset = tabBar.isHidden ? TimelinePreviewLayout.titleInset : VideoTabBar.barHeight
        let card = TimelinePreviewLayout.fit(in: videoBounds, controls: controls.frame, anchorX: x,
                                             width: preview.requestedWidth, timeWidth: preview.timeWidth,
                                             topInset: inset)
        // The engine draws subtitles beneath this view. Temporarily yield
        // overlapping HUDs instead of moving the preview off the pointer.
        for overlay in [info, toast] {
            let dim = !overlay.isHidden && !card.isEmpty && card.intersects(overlay.frame)
            let alpha: CGFloat = dim ? 0 : 1
            if overlay.alphaValue != alpha { overlay.alphaValue = alpha }
        }
        preview.place(in: card)
    }

    private func hidePreview() {
        previewFraction = nil
        info.alphaValue = 1
        toast.alphaValue = 1
        preview.hide()
    }

    func hover(_ value: Double?, duration: Double, file: URL? = nil, width: CGFloat = 0) {
        guard let value, value.isFinite, !controls.isHidden, !controls.isRepositioning, duration.isFinite, duration > 0 else {
            hidePreview()
            return
        }
        controls.markerPopup.dismiss()
        previewFraction = controls.seek.pointerFraction ?? value
        preview.show(url: audioOnly ? nil : file, fraction: value, duration: duration,
                     width: width, fine: controls.seek.isFineSeeking, fps: controls.seek.mediaFPS)
        layoutPreview()
    }
    func show(_ text: String, seconds: Double = 1.25) {
        toastWork?.cancel()
        toastText.stringValue = text
        toast.isHidden = false
        needsLayout = true
        let work = DispatchWorkItem { [weak self] in
            self?.toast.isHidden = true
            self?.needsLayout = true
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    override func mouseDown(with event: NSEvent) {
        down = event.locationInWindow
        if event.clickCount == 2 {
            click?.cancel()
            down = nil
            onButton?(.doubleClick, event)
        }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let down else { return }
        let p = event.locationInWindow
        if hypot(p.x - down.x, p.y - down.y) > 3 {
            self.down = nil
            if window?.styleMask.contains(.fullScreen) == false { window?.performDrag(with: event) }
        }
    }
    override func mouseUp(with event: NSEvent) {
        guard down != nil else { return }
        down = nil
        click?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onButton?(.click, event) }
        click = work
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
    }
    override func otherMouseDown(with event: NSEvent) {
        switch event.buttonNumber {
        case 2: onButton?(.middleClick, event)
        case 3: onButton?(.backButton, event)
        case 4: onButton?(.forwardButton, event)
        default: break
        }
    }
    override func rightMouseDown(with event: NSEvent) { onButton?(.rightClick, event) }
    override func scrollWheel(with event: NSEvent) { onScroll?(event) }
    override func magnify(with event: NSEvent) { onMagnify?(event) }
    private func draggedFiles(_ sender: NSDraggingInfo) -> [URL] {
        let files = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                  options: [.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        return files.filter { $0.hasDirectoryPath || MediaLibrary.isMedia($0) || MediaLibrary.isSubtitle($0)
            || (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }

    private func zone(_ sender: NSDraggingInfo) -> DropTarget {
        .resolve(convert(sender.draggingLocation, from: nil), in: videoBounds,
                 subtitlesOnly: incoming.allSatisfy(MediaLibrary.isSubtitle))
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        incoming = draggedFiles(sender)
        guard !incoming.isEmpty else { endDrop(); return [] }
        controls.markerPopup.dismiss()
        controls.seek.resetHover()
        playlist.endPreview()
        return draggingUpdated(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !incoming.isEmpty else { return [] }
        dropOverlay.display(zone(sender))
        return .copy
    }

    private func endDrop() {
        dropOverlay.display(nil)
        incoming.removeAll()
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { endDrop() }
    override func draggingEnded(_ sender: NSDraggingInfo) { endDrop() }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) { endDrop() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { endDrop() }
        guard !incoming.isEmpty, let onDrop else { return false }
        onDrop(incoming, zone(sender))
        return true
    }
}

/// Small, non-interactive HUD. Only values that change are redrawn.
final class PlaybackReadout: NSView {
    private let title = playerLabel("", .systemFont(ofSize: 13, weight: .semibold))
    private let symbol = NSImageView()
    private var lines: [(label: NSTextField, value: NSTextField)] = []
    private var rows: [PerformanceMetrics.Row] = []
    var rowCountChanged: (() -> Void)?
    var idealHeight: CGFloat { 48 + CGFloat(lines.count) * 21 }
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        symbol.image = NSImage(systemSymbolName: "speedometer", accessibilityDescription: "播放信息")
        symbol.contentTintColor = .systemBlue
        title.alignment = .left
        addSubview(symbol)
        addSubview(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(title name: String, rows: [PerformanceMetrics.Row]) {
        if name != title.stringValue { title.stringValue = name }
        guard self.rows != rows else { return }
        self.rows = rows
        if lines.count != rows.count {
            for line in lines {
                line.label.removeFromSuperview()
                line.value.removeFromSuperview()
            }
            lines = rows.map { _ in
                let label = playerLabel("", .systemFont(ofSize: 12), color: .secondaryLabelColor)
                let value = playerLabel("", .monospacedDigitSystemFont(ofSize: 12, weight: .medium))
                label.alignment = .left
                value.alignment = .left
                addSubview(label)
                addSubview(value)
                return (label, value)
            }
            needsLayout = true
            rowCountChanged?()
        }
        updateValues()
    }

    private func updateValues() {
        for (line, row) in zip(lines, rows) {
            if line.label.stringValue != row.name { line.label.stringValue = row.name }
            let value = bounds.width < 295 && row.name == "帧率"
                ? row.value.replacingOccurrences(of: "实测渲染", with: "实测") : row.value
            if line.value.stringValue != value { line.value.stringValue = value }
        }
    }

    override func layout() {
        super.layout()
        let small = bounds.width < 295 || bounds.height < idealHeight - 10
        let inset: CGFloat = small ? 10 : 16
        let valueX = inset + (small ? 49 : 64)
        let fontSize: CGFloat = small ? 11 : 12
        let firstY: CGFloat = small ? 29 : 36
        let step = max(0, bounds.height - firstY - (small ? 7 : 12)) / CGFloat(max(1, lines.count))
        symbol.frame = NSRect(x: inset, y: firstY / 2 - 8, width: 17, height: 17).integral
        title.frame = NSRect(x: inset + 22, y: firstY / 2 - 8, width: max(0, bounds.width - 2 * inset - 22), height: 19)
        for (index, line) in lines.enumerated() {
            let y = round(firstY + step * CGFloat(index))
            line.label.font = .systemFont(ofSize: fontSize)
            line.value.font = .monospacedDigitSystemFont(ofSize: fontSize, weight: .medium)
            line.label.frame = NSRect(x: inset, y: y, width: valueX - inset, height: ceil(step))
            line.value.frame = NSRect(x: valueX, y: y, width: max(0, bounds.width - inset - valueX), height: ceil(step))
        }
        updateValues()
    }
}
