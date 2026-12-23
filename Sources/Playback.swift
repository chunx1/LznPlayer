import AppKit

extension PlayerController {
    func connectUI() {
        connectTabs()
        connectMarkers()
        ui.welcome.onOpen = { [weak self] in self?.choose() }
        ui.welcome.onDefaultPlayer = { [weak self] in self?.showAdvanced("associations") }
        ui.welcome.recent.run = { [weak self] button in self?.popup(.recent, from: button) }
        ui.onButton = { [weak self] input, event in
            guard let self else { return }
            let action = self.bindings.action(for: input, onWelcomeScreen: self.active == nil)
            self.perform(action, event: event)
        }
        ui.onScroll = { [weak self] in self?.wheel($0) }
        ui.onDrop = { [weak self] files, target in
            self?.handleDrop(files, target: target)
        }
        ui.onMagnify = { [weak self] in self?.magnify($0) }
        ui.mini.back.run = { [weak self] _ in self?.toggleMiniPlayer() }
        ui.mini.play.run = { [weak self] _ in self?.togglePlay() }
        ui.mini.next.run = { [weak self] _ in self?.adjacent(1) }
        bar.open.run = { [weak self] _ in self?.choose() }
        bar.previous.run = { [weak self] _ in self?.adjacent(-1) }
        bar.next.run = { [weak self] _ in self?.adjacent(1) }
        bar.rotate.isEnabled = false
        bar.rotate.run = { [weak self] _ in self?.perform(.rotate) }
        bar.autoNext.run = { [weak self] _ in self?.toggleAutoNext() }
        bar.repeatButton.run = { [weak self] _ in
            guard let self else { return }
            self.setRepeatMode(self.repeatMode.next)
        }
        updatePlaybackOrder()
        bar.play.run = { [weak self] _ in self?.togglePlay() }
        bar.fullscreen.run = { [weak self] _ in self?.toggleFullScreen() }
        bar.list.run = { [weak self] _ in self?.toggleSidebarTab(markers: false) }
        bar.captions.run = { [weak self] in self?.popup(.tracks, from: $0) }
        bar.speed.run = { [weak self] in self?.popup(.speed, from: $0) }
        bar.speaker.run = { [weak self] _ in self?.toggleMute() }
        bar.volume.onChange = { [weak self] fraction, _ in self?.setVolume((fraction*100).rounded()) }
        bar.seek.onHover = { [weak self] fraction in
            guard let self else { return }
            let width = self.defaults.double(forKey: "preview.width")
            self.ui.hover(fraction, duration: self.duration, file: self.active, width: width)
        }
        bar.seek.onChange = { [weak self] value, finished in self?.scrub(value, finished) }
        ui.playlist.settingsButton.run = { [weak self] in self?.popup(.playlistSettings, from: $0) }
        ui.playlist.onOpenPlaylist = { [weak self] in
            guard let self else { return }
            self.invalidateFileScans()
            self.resetTabs()
            self.jumps.clear()
            self.shuffle = ShuffleQueue()
            if self.library.current == nil { self.stop() }
            else { self.loadCurrent() }
        }
        ui.playlist.onClearHistory = { [weak self] in self?.confirmClearHistory() }
        ui.playlist.onClose = { [weak self] in self?.togglePlaylist() }
        ui.playlist.onAdd = { [weak self] in self?.choose(adding: true) }
        ui.playlist.onAddFolderVideos = { [weak self] file in self?.addFolderVideos(for: file) }
        ui.playlist.onPlay = { [weak self] index in self?.playPlaylistItem(index) }
        ui.playlist.onRevealFile = { [weak self] file in self?.revealInFinder(file) }
        ui.playlist.onSeek = { [weak self] file, fraction in
            self?.seekFromPlaylist(file, fraction: fraction)
        }
        ui.playlist.onRemove = { [weak self] index in self?.removePlaylistItem(index) }
        ui.playlist.onTrash = { [weak self] request in self?.trashPlaylistSource(request) }
        ui.playlist.onMove = { [weak self] from, to in
            guard let self else { return }
            self.library.move(from: from, to: to)
            self.ui.playlist.refresh(self.library)
        }
    }

    func togglePlay() {
        guard loaded else {
            if active == nil {
                if library.current != nil { loadCurrent() }
                else if !library.items.isEmpty { playIndex(0) }
                else { choose() }
            }
            return
        }
        if ended { replay() }
        else { pause(!paused) }
        ui.playbackIndicator.show(paused: paused)
    }
    func pause(_ flag: Bool) {
        // Scrubbing and tab restoration also change pause state silently.
        ui.playbackIndicator.hideIndicator()
        engine.setString("pause", value: flag ? "yes" : "no")
        paused = flag
        updatePlayIcon()
        reveal()
    }
    func replay() {
        seek(to: trim.intro)
        pause(false)
    }
    func resetSeeking() {
        settleTimer?.invalidate()
        settleTimer = nil
        pacing = SeekPacing()
    }
    private func sendSeek(_ target: Double, precise: Bool) {
        // Test the requested time, never the approximate keyframe returned
        // by the decoder. A gesture within the interval keeps looping.
        if precise, let a = loopStart, let b = loopEnd, !(a...b).contains(target) {
            clearLoop(silent: true)
        }
        engine.command(["seek", String(target), precise ? "absolute+exact" : "absolute+keyframes"])
    }
    func seek(to value: Double, precise: Bool = true) {
        guard loaded, value.isFinite else { return }
        resetSeeking()
        let target = min(duration > 0 ? duration : .greatestFiniteMagnitude, max(0, value))
        ended = false
        sendSeek(target, precise: precise)
        time = target
        updateTime()
    }
    // Use a single pending exact request even with 120 Hz mouse input.
    // The common run-loop mode also fires when AppKit is tracking the slider.
    private func settle(at target: Double, after delay: TimeInterval) {
        settleTimer?.invalidate()
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] timer in
            guard let self, self.settleTimer === timer, self.loaded else { return }
            self.settleTimer = nil
            if self.pacing.exactTarget != target {
                self.sendSeek(target, precise: true)
                self.pacing.markExact(target)
            }
        }
        settleTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    func rememberJump(nudge: Bool = false) {
        guard let active, loaded else { return }
        jumps.record(.init(file: active, seconds: time, duration: duration, paused: paused), nudge: nudge)
    }

    func undoSeek() {
        guard !bar.seek.dragging, let entry = jumps.pop(in: library.items) else {
            ui.show("没有可撤销的跳转")
            return
        }
        seekFromPlaylist(entry.file, fraction: entry.seconds / entry.duration, undoPaused: entry.paused)
    }

    func jump(_ by: Double) {
        guard loaded, !pacing.dragging, by.isFinite else { return }
        rememberJump(nudge: true)
        let target = min(duration > 0 ? duration : .greatestFiniteMagnitude, max(0, time + by))
        let request = pacing.nudge(at: ProcessInfo.processInfo.systemUptime)
        ended = false
        if request == .exact {
            settleTimer?.invalidate()
            settleTimer = nil
            sendSeek(target, precise: true)
        } else {
            if request == .preview { sendSeek(target, precise: false) }
            settle(at: target, after: 0.095)
        }
        time = target
        updateTime()
        ui.show("\(by < 0 ? "−" : "+")\(Int(abs(by))) 秒   \(clockText(time))", seconds: 0.8)
    }
    func scrub(_ fraction: Double, _ finished: Bool) {
        guard loaded, fraction.isFinite, duration > 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if !pacing.dragging {
            rememberJump()
            resetSeeking()
            pacing.beginDrag(at: now, playing: !paused)
            if !paused { pause(true) }
        }
        let target = ThumbnailSeekGesture.time(at: fraction, duration: duration, fps: bar.seek.mediaFPS)
        ended = false
        time = target
        updateTime()
        if finished {
            if pacing.exactTarget != target { sendSeek(target, precise: true) }
            let resume = pacing.resumeAfterDrag
            resetSeeking()
            if resume { pause(false) }
            reveal()
        } else {
            if pacing.preview(at: now, target: target, fine: bar.seek.isFineSeeking) {
                sendSeek(target, precise: false)
            }
            settle(at: target, after: bar.seek.isFineSeeking ? 0.08 : 0.14)
        }
    }
    func step(_ forward: Bool) {
        guard loaded else { return }
        resetSeeking()
        ended = false
        if !paused { pause(true) }
        engine.command([forward ? "frame-step" : "frame-back-step"])
        ui.show(forward ? "下一帧" : "上一帧", seconds: 0.65)
    }
    func setSpeed(_ newValue: Double) {
        let rate = min(4, max(0.1, (newValue * 100).rounded()/100))
        guard engine.setString("speed", value: String(rate)) else { return }
        speed = rate
        bar.speed.title = "\(rate)×"
        ui.show("播放速度  \(rate)×")
    }
    func setVolume(_ newValue: Double, show: Bool = true) {
        volume = min(100, max(0, newValue.rounded()))
        engine.setString("volume", value: String(volume))
        defaults.set(volume, forKey: "volume")
        if muted { muted = false; engine.setString("mute", value: "no") }
        updateSpeaker()
        if show { ui.show("音量  \(Int(volume))%", seconds: 0.8) }
    }
    func toggleMute() {
        muted.toggle()
        engine.setString("mute", value: muted ? "yes" : "no")
        updateSpeaker()
        ui.show(muted ? "静音" : "音量  \(Int(volume))%")
    }
    func updateSpeaker() {
        let name = muted || volume == 0 ? "speaker.slash.fill" : "speaker.wave.\(volume < 34 ? 1 : volume < 67 ? 2 : 3).fill"
        bar.speaker.setIcon(name, hint(muted ? "取消静音" : "静音", .mute))
        bar.volume.fraction = muted ? 0 : volume/100
    }

    func markLoop(start: Bool) {
        guard loaded, duration > 0 else { return }
        let point = number("time-pos", fallback: time)
        if start {
            clearLoop(silent: true)
            loopStart = point
            engine.setString("ab-loop-a", value: String(point))
            ui.show("循环起点  \(clockText(point))")
        } else {
            guard let a = loopStart, point > a + 0.05 else { ui.show("请先在更早的位置按 [ 设置起点"); return }
            loopEnd = point
            engine.setString("ab-loop-b", value: String(point))
            ui.show("区间循环  \(clockText(a)) – \(clockText(point))")
        }
        bar.seek.range = (loopStart.map { $0/duration }, loopEnd.map { $0/duration })
    }
    func clearLoop(silent: Bool = false) {
        if loopStart != nil || loopEnd != nil {
            engine.setString("ab-loop-b", value: "no")
            engine.setString("ab-loop-a", value: "no")
        }
        loopStart = nil
        loopEnd = nil
        bar.seek.range = (nil, nil)
        if !silent { ui.show("已取消区间循环") }
    }
    func setZoom(_ value: Double) {
        let zoom = min(3, max(-1, value))
        engine.setString("video-zoom", value: String(zoom))
        ui.show("画面缩放  \(Int(pow(2, zoom) * 100))%")
    }
    func toggleSubtitles() {
        guard loaded else { return }
        let visible = engine.getString("sub-visibility") == "yes"
        engine.setString("sub-visibility", value: visible ? "no" : "yes")
        engine.setString("secondary-sub-visibility", value: visible ? "no" : "yes")
        ui.show(visible ? "隐藏字幕" : "显示字幕")
    }
    func toggleInfo() {
        guard loaded else { return }
        // Decide from the state the user actually sees, before leaving PiP
        // restores the previous window's HUD.
        let show = ui.info.isHidden
        if miniState != nil { toggleMiniPlayer() }
        ui.info.isHidden = !show
        ui.displayControls(!bar.isHidden)
        ui.needsLayout = true
        // The panel's own button already schedules a refresh after its action.
        if window.isKeyWindow, advanced?.isVisible(page: "performance") == true { advanced?.refresh() }
        refreshInfo(force: true)
    }

    func refreshInfo(force: Bool = false) {
        let panel = advanced?.isVisible(page: "performance") == true
        guard loaded, !ui.info.isHidden || panel else {
            performanceMonitor.reset()
            return
        }
        let visible = window.occlusionState.contains(.visible)
        let overlay = !ui.info.isHidden && (visible || force)
        guard overlay || panel else {
            performanceMonitor.reset()
            return
        }
        guard let reading = performanceMonitor.sample(now: ProcessInfo.processInfo.systemUptime,
            count: engine.renderedFrameCount, visible: visible, paused: paused, speed: speed, force: force) else { return }
        let stats = PerformanceMetrics(string: engine.getString, number: engine.getDouble,
                                       rendering: reading, audioOnly: ui.audioOnly)
        if overlay {
            let name = library.isPrivateSession ? "无痕播放" : active?.lastPathComponent ?? playerName
            let progress = String(format: "%.3f 秒 · %g×", time, speed)
            ui.details.update(title: name, rows: stats.rows + [.init(name: "进度", value: progress)])
        }
        if panel { advanced?.updateInfo("performance.status", text: stats.summary) }
    }
}
