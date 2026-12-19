import AppKit

/// Keep the original mpv surface alive when switching to a small floating
/// window. There is no second player, screen capture or playback hand-off.
struct NormalWindowState {
    let frame: NSRect
    let level: NSWindow.Level
    let sidebar: Bool
    let info: Bool
    let aspect: CGFloat?
}

final class MiniControls: NSView {
    private let pane = GlassPane(radius: 21)
    let back = ActionButton("pip.exit", "返回普通窗口  Esc", size: 17)
    let play = ActionButton("play.fill", "播放", size: 20)
    let next = ActionButton("forward.end.fill", "下一项", size: 14)
    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(pane)
        [back, play, next].forEach { pane.body.addSubview($0) }
        isHidden = true
    }
    required init?(coder: NSCoder) { nil }
    override func layout() {
        super.layout()
        pane.frame = bounds
        for (i, button) in [back, play, next].enumerated() {
            button.frame = NSRect(x: 7 + CGFloat(i) * 43, y: 4, width: 38, height: 34)
        }
    }
}

extension PlayerController {
    func applyWindowStyle() {
        guard !fullScreen, !transitioningFullscreen else { return }
        let borderless = miniState != nil || defaults.bool(forKey: "window.borderless")
        var mask: NSWindow.StyleMask = [.resizable, .closable, .miniaturizable]
        if !borderless { mask.formUnion([.titled, .fullSizeContentView]) }
        if window.styleMask != mask {
            let frame = window.frame
            window.styleMask = mask
            if !borderless {
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
            }
            window.setFrame(frame, display: true)
            window.makeFirstResponder(ui)
            ui.needsLayout = true
        }
    }

    func toggleMiniPlayer() {
        guard !fullScreen && !transitioningFullscreen else { ui.show("请先退出全屏"); return }
        if let saved = miniState {
            miniState = nil
            window.collectionBehavior = [.fullScreenPrimary]
            window.level = saved.level
            ui.miniMode = false
            applyWindowStyle()
            let screen = window.screen?.visibleFrame ?? saved.frame
            setVideoFrame(saved.frame, in: screen)
            if saved.aspect != videoWindowSizing.aspect {
                applyVideoSizing(fit: defaults.bool(forKey: "window.fitVideo"))
            }
            if saved.sidebar { togglePlaylist() }
            ui.info.isHidden = !saved.info || !loaded
        } else {
            guard canCapture, let screen = window.screen else { return }
            let sidebar = !ui.sidebar.isHidden
            if sidebar { togglePlaylist() }
            miniState = NormalWindowState(frame: window.frame, level: window.level, sidebar: sidebar,
                                          info: !ui.info.isHidden, aspect: videoWindowSizing.aspect)
            ui.info.isHidden = true
            ui.miniMode = true
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.level = .floating
            applyWindowStyle()
            let visible = screen.visibleFrame
            let ratio = videoWindowSizing.aspect ?? 16.0/9
            let bounds = visible.insetBy(dx: 18, dy: 18)
            let geometry = VideoWindowGeometry(screen: bounds, sidebar: false, mini: true, aspect: ratio)
            let w: CGFloat = min(ratio < 1 ? 254 : 398, visible.height * 0.56 * ratio)
            let frame = NSRect(x: bounds.maxX - w, y: bounds.maxY - w / ratio, width: w, height: w / ratio)
            setVideoFrame(geometry.fitted(frame), in: visible)
        }
        ui.displayControls(ui.playingFile)
        ui.layoutSubtreeIfNeeded()
        if window.isVisible { window.makeKeyAndOrderFront(nil) }
        reveal()
        refreshAdvanced()
    }

    func windowDidMiniaturize(_ notification: Notification) {
        if defaults.bool(forKey: "window.pauseOnMinimize"), loaded && !paused { pause(true) }
    }
}
