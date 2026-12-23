import AppKit

struct VideoWindowSizing {
    var aspect: CGFloat?
    var original: NSRect?
    var expanded: NSRect?
    struct LiveResize {
        let start: NSRect
        let drag: VideoResizeDrag?
        var target: NSSize?
    }
    var live: LiveResize?
    // A portrait clip can be limited by the bottom edge. Remember the user's
    // requested long edge until they resize the video area themselves.
    var lastFit: (videoSize: NSSize, longEdge: CGFloat)?
    var pendingFit = false
    var applyingFrame = false
}

extension PlayerController {
    private var fitVideo: Bool { defaults.bool(forKey: "window.fitVideo") }
    private var lockAspect: Bool { defaults.bool(forKey: "window.lockAspect") }

    private func geometry(in screen: NSRect) -> VideoWindowGeometry? {
        guard let ratio = videoWindowSizing.aspect else { return nil }
        return VideoWindowGeometry(screen: screen, sidebar: !ui.sidebar.isHidden, mini: miniState != nil, aspect: ratio)
    }

    func resetVideoSizing(stopped: Bool = false) {
        videoWindowSizing.aspect = nil
        videoWindowSizing.pendingFit = false
        if stopped { applyVideoSizing(fit: false) }
    }

    func updateVideoSizing() {
        guard loaded else { return }
        if ui.audioOnly {
            resetVideoSizing(stopped: true)
            return
        }
        // mpv's display dimensions already account for pixel aspect, filters,
        // manual aspect override and crop. Rotation is a separate transform.
        guard let ratio = VideoWindowGeometry.displayAspect(width: number("video-out-params/dw"),
                                                            height: number("video-out-params/dh"),
                                                            rotation: number("video-out-params/rotate")),
              ratio != videoWindowSizing.aspect else { return }
        videoWindowSizing.aspect = ratio
        applyVideoSizing(fit: fitVideo)
    }

    func applyVideoSizing(fit: Bool) {
        videoWindowSizing.pendingFit = fit
        guard !fullScreen, !transitioningFullscreen, videoWindowSizing.live == nil,
              let screen = window.screen?.visibleFrame else { return }
        let frame = window.frame
        if fit, let geometry = geometry(in: screen) {
            func videoSize(_ rect: NSRect) -> NSSize {
                NSSize(width: geometry.videoWidth(rect.width), height: rect.height)
            }
            let current = videoSize(frame)
            let previous = videoWindowSizing.lastFit
            let edge = previous.flatMap { $0.videoSize == current ? $0.longEdge : nil } ?? max(current.width, current.height)
            setVideoFrame(geometry.fitted(frame, preferredLongEdge: edge), in: screen)
            videoWindowSizing.lastFit = (videoSize(window.frame), edge)
        } else {
            setVideoFrame(frame, in: screen)
        }
        videoWindowSizing.pendingFit = false
    }

    func setVideoFrame(_ proposed: NSRect, in screen: NSRect) {
        videoWindowSizing.applyingFrame = true
        defer { videoWindowSizing.applyingFrame = false }
        // Round the top edge and height independently. Rounding the lower
        // edge instead can move the top by one backing pixel on each switch.
        let scale = window.backingScaleFactor
        func align(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let height = align(proposed.height)
        let frame = NSRect(x: align(proposed.minX), y: align(proposed.maxY) - height,
                           width: align(proposed.width), height: height)
        let extra: CGFloat = ui.sidebar.isHidden ? 0 : PlaylistGeometry.width
        let standard = miniState == nil ? NSSize(width: PlaylistGeometry.minimumVideoWidth + extra, height: 330)
                                        : NSSize(width: 220, height: 150)
        let minimum = lockAspect ? geometry(in: screen)?.minimumSize ?? standard : standard
        // A portrait video or a small display may legitimately need less
        // space than the default minimum. Never let a preference move a
        // window that the user explicitly chose to keep at its current size.
        window.contentMinSize = NSSize(width: min(minimum.width, frame.width), height: min(minimum.height, frame.height))
        if window.frame != frame { window.setFrame(frame, display: true) }
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        videoWindowSizing.lastFit = nil
        // A resize initiated outside the content may enter native tracking
        // without a mouseDown. Retain the edge until the end notification.
        let drag = window.resizeDrag ?? VideoResizeDrag(frame: window.frame, point: window.mouseLocationOutsideOfEventStream)
        videoWindowSizing.live = .init(start: window.frame, drag: drag)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard sender === window, !videoWindowSizing.applyingFrame, !transitioningFullscreen,
              !fullScreen, lockAspect, let screen = sender.screen?.visibleFrame,
              let geometry = geometry(in: screen) else { return frameSize }
        guard let live = videoWindowSizing.live else {
            return geometry.resized(frameSize, from: sender.frame.size)
        }
        let size = geometry.resized(frameSize, from: live.start.size, current: sender.frame.size, drag: live.drag)
        videoWindowSizing.live?.target = size
        return size
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        let live = videoWindowSizing.live
        videoWindowSizing.live = nil
        if videoWindowSizing.pendingFit { applyVideoSizing(fit: true); return }
        guard lockAspect, !fullScreen, !transitioningFullscreen,
              let screen = window.screen?.visibleFrame, let geometry = geometry(in: screen) else { return }
        if let live, let drag = window.resizeDrag ?? live.drag {
            // A quick drag can start and finish without a size proposal.
            // Otherwise keep the requested height even if AppKit applied
            // only that dimension. Re-fitting by the long edge would undo it.
            if live.target == nil && window.frame == drag.start && drag.proposed != drag.start.size {
                let size = geometry.resized(drag.proposed, from: drag.start.size, drag: drag)
                setVideoFrame(geometry.anchoredFrame(size, for: drag), in: screen)
                return
            }
            if drag.horizontal == 0 {
                let frame = window.frame
                let size = live.target ?? geometry.resized(frame.size, from: drag.start.size, drag: drag)
                // Preserve the system's position if both axes are already aligned.
                let aligned = abs(frame.width - size.width) < 1 && abs(frame.height - size.height) < 1
                setVideoFrame(aligned ? frame : geometry.anchoredFrame(size, for: drag), in: screen)
                return
            }
        }
        applyVideoSizing(fit: true)
    }

    func savedVideoFrame(in screen: NSRect) -> NSRect {
        if let saved = miniState { return saved.frame }
        guard let expanded = videoWindowSizing.expanded else { return window.frame }
        return PlaylistGeometry.closing(window.frame, openedFrom: videoWindowSizing.original, expanded: expanded,
                                        in: screen, minimumWidth: videoWindowSizing.aspect == nil ? PlaylistGeometry.minimumVideoWidth : 0)
    }

    // Preserve the original video size when docking the playlist. If a
    // screen edge makes that impossible, reduce both dimensions together.
    func resizeForSidebar() {
        guard !fullScreen, !transitioningFullscreen, let screen = window.screen?.visibleFrame else { return }
        let current = window.frame
        if !ui.sidebar.isHidden && videoWindowSizing.expanded == nil {
            videoWindowSizing.original = current
            var frame = PlaylistGeometry.opening(current, in: screen)
            if let geometry = geometry(in: screen), lockAspect || videoWindowSizing.pendingFit ||
                (fitVideo && abs(current.width - current.height * geometry.aspect) < 1) {
                frame = geometry.fitted(frame)
            }
            setVideoFrame(frame, in: screen)
            videoWindowSizing.expanded = window.frame
        } else if ui.sidebar.isHidden && videoWindowSizing.expanded != nil {
            var frame = savedVideoFrame(in: screen)
            videoWindowSizing.original = nil
            videoWindowSizing.expanded = nil
            if let geometry = geometry(in: screen), lockAspect || videoWindowSizing.pendingFit {
                frame = geometry.fitted(frame)
            }
            setVideoFrame(frame, in: screen)
        } else {
            applyVideoSizing(fit: videoWindowSizing.pendingFit)
        }
        videoWindowSizing.pendingFit = false
    }
}
