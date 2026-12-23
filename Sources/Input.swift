import AppKit

extension PlayerController {
    var volumeStep: Double { defaults.double(forKey: "volumeStep") }

    func wheel(_ event: NSEvent) {
        guard loaded, event.momentumPhase.isEmpty else { return }
        let precise = event.hasPreciseScrollingDeltas
        let vertical = event.scrollingDeltaY
        let horizontal = event.scrollingDeltaX
        if event.phase == .began || event.timestamp - lastGesture > 0.18 || !precise {
            scrollingHorizontally = abs(horizontal) > abs(vertical)
            wheelAccumulator = 0
        }
        lastGesture = event.timestamp
        let input: ScrollInput = scrollingHorizontally
            ? (precise ? .horizontalTrackpad : .horizontalWheel) : (precise ? .trackpad : .wheel)
        let action = bindings.scroll(input)
        var delta = scrollingHorizontally ? -horizontal : vertical
        // Playback follows the fingers (up and right increase). Only a mouse
        // wheel can opt in to the system's content-scrolling direction.
        let followSystem = !precise && defaults.bool(forKey: "naturalWheel")
        if event.isDirectionInvertedFromDevice && !followSystem {
            delta = -delta
        }
        guard delta != 0 else { return }
        if precise {
            wheelAccumulator += delta
            let threshold: CGFloat = action == .volume ? 10 : action == .playlist ? 100 : 24
            let ticks = (wheelAccumulator / threshold).rounded(.towardZero)
            guard ticks != 0 else { return }
            wheelAccumulator -= ticks * threshold
            scrollAction(action, ticks: ticks, precise: true)
        } else {
            scrollAction(action, ticks: delta > 0 ? 1 : -1, precise: false)
        }
    }

    func magnify(_ event: NSEvent) {
        guard loaded else { return }
        let action = bindings.scroll(.pinch)
        if action == .zoom { setZoom(number("video-zoom") + event.magnification); return }
        if event.phase == .began { pinchAccumulator = 0 }
        let threshold = action == .playlist ? 0.4 : 0.06
        pinchAccumulator += event.magnification
        let ticks = (pinchAccumulator / threshold).rounded(.towardZero)
        guard ticks != 0 else { return }
        pinchAccumulator -= ticks * threshold
        scrollAction(action, ticks: ticks, precise: true)
    }

    private func scrollAction(_ action: ScrollAction, ticks: Double, precise: Bool) {
        switch action {
        case .none: break
        case .seek: jump(ticks * (precise ? 1 : Double(seekStep)))
        case .volume: setVolume(volume + ticks * (precise ? 2 : volumeStep))
        case .speed: setSpeed(speed + ticks * 0.1)
        case .zoom: setZoom(number("video-zoom") + ticks * 0.1)
        case .playlist: adjacent(ticks > 0 ? 1 : -1)
        }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            if !ui.playlist.trashPopup.isHidden { ui.playlist.trashPopup.dismiss() }
            else if !bar.markerPopup.isHidden { bar.markerPopup.dismiss() }
            else if miniState != nil { toggleMiniPlayer() }
            else if !ui.sidebar.isHidden { togglePlaylist() }
            else if !ui.info.isHidden { toggleInfo() }
            else if fullScreen { toggleFullScreen() }
            else if window.level == .floating { window.level = .normal }
            return true
        }
        guard let action = bindings.action(for: event) else { return false }
        if !event.isARepeat || action.allowsRepeat { perform(action, event: event) }
        return true
    }

    func revealInFinder(_ file: URL) {
        // External volumes can be slow or disconnected. Only check on request.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let exists = FileManager.default.fileExists(atPath: file.path)
            DispatchQueue.main.async { [weak self] in
                if exists { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                else { self?.ui.show("找不到文件，请检查文件位置或磁盘连接") }
            }
        }
    }

    func perform(_ action: PlayerAction, event: NSEvent? = nil) {
        switch action {
        case .none: reveal()
        case .playPause: togglePlay()
        case .stop: stop()
        case .previous: adjacent(-1)
        case .next: adjacent(1)
        case .backward: jump(-Double(seekStep))
        case .forward: jump(Double(seekStep))
        case .backward1: jump(-1)
        case .forward1: jump(1)
        case .backward10: jump(-10)
        case .forward10: jump(10)
        case .backward30: jump(-30)
        case .forward30: jump(30)
        case .start, .end:
            guard loaded else { return }
            rememberJump()
            seek(to: action == .start ? 0 : duration - 0.1)
        case .undoSeek: undoSeek()
        case .frameBack: step(false)
        case .frameNext: step(true)
        case .normalSpeed: setSpeed(1)
        case .slower: setSpeed(speed - 0.1)
        case .faster: setSpeed(speed + 0.1)
        case .volumeUp: setVolume(volume + volumeStep)
        case .volumeDown: setVolume(volume - volumeStep)
        case .mute: toggleMute()
        case .subtitles: toggleSubtitles()
        case .subtitleEarlier: adjustSubtitle(-0.1)
        case .subtitleLater: adjustSubtitle(0.1)
        case .subtitleReset: adjustSubtitle(0)
        case .subtitleLarger, .subtitleSmaller, .subtitleUp, .subtitleDown: adjustSubtitleStyle(action)
        case .subtitleNext, .audioNext: cycleTrack(subtitle: action == .subtitleNext)
        case .loopA: markLoop(start: true)
        case .loopB: markLoop(start: false)
        case .loopClear: clearLoop()
        case .zoomIn: setZoom(number("video-zoom") + 0.1)
        case .zoomOut: setZoom(number("video-zoom") - 0.1)
        case .zoomReset: setZoom(0)
        case .rotate: rotate()
        case .screenshot: screenshot()
        case .hidePlayer: hidePlayer()
        case .copyFrame: copyFrame()
        case .miniPlayer: toggleMiniPlayer()
        case .duplicateTab: duplicateTab()
        case .previousTab: cycleTab(-1)
        case .nextTab: cycleTab(1)
        case .fullScreen: toggleFullScreen()
        case .playlist: toggleSidebarTab(markers: false)
        case .markers: toggleSidebarTab(markers: true)
        case .markClip: markClip()
        case .info: toggleInfo()
        case .pin: pin()
        case .open: choose()
        case .append: choose(adding: true)
        case .openSubtitle: if loaded { choose(subtitles: true) }
        case .revealFile:
            if let active { revealInFinder(active) }
        case .feedback:
            if !openFeedbackPage(AboutPanel.feedbackURL) {
                aboutPanel.showWindow(nil)
                ui.show("无法打开浏览器，请通过邮件反馈")
            }
        case .preferences: preferences.show()
        case .menu:
            reveal()
            if let event, event.type != .keyDown {
                NSMenu.popUpContextMenu(menu(.context), with: event, for: ui)
            } else {
                menu(.context).popUp(positioning: nil, at: NSPoint(x: ui.videoBounds.midX, y: ui.bounds.midY), in: ui)
            }
        }
    }

    func hint(_ label: String, _ action: PlayerAction) -> String {
        let key = bindings.label(for: action)
        return key.isEmpty ? label : label + "  " + key
    }
    func refreshShortcuts() {
        updatePlayIcon()
        updateSpeaker()
        setFullScreenIcon()
        ui.tabBar.setDuplicateHint(hint("在新标签页中打开当前视频", .duplicateTab))
        updateMarkerButton()
        bar.list.setIcon("list.bullet", hint("播放列表", .playlist))
        updateRotationButton()
        bar.previous.setIcon("backward.end.fill", hint("上一个", .previous))
        bar.next.setIcon("forward.end.fill", hint("下一个", .next))
        bar.open.setIcon("folder", hint("打开文件", .open))
        let keys = [PlayerAction.slower, .normalSpeed, .faster].map { bindings.label(for: $0) }.filter { !$0.isEmpty }
        bar.speed.setIcon("", keys.isEmpty ? "播放速度" : "播放速度  " + keys.joined(separator: " / "))
    }
}
