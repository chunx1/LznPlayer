import AppKit

extension PlayerController {
    var repeatMode: RepeatMode {
        RepeatMode(rawValue: defaults.string(forKey: "playback.repeat") ?? "") ?? .off
    }

    // Looping temporarily overrides the user's ordinary end-of-file preference.
    var autoNext: Bool {
        switch repeatMode {
        case .off: return defaults.bool(forKey: "autoNext")
        case .list: return true
        case .one: return false
        }
    }

    func updatePlaybackOrder() {
        let mode = repeatMode, enabled = autoNext
        bar.autoNext.setIcon(enabled ? "play.square.stack.fill" : "play.square.stack",
                             enabled ? "自动播放下一项已开启，点击关闭" : "自动播放下一项已关闭，点击开启")
        bar.autoNext.highlightedAction = enabled
        let current = mode == .off ? "循环已关闭" : mode.title
        let action = mode.next == .off ? "点击关闭循环" : "点击切换到" + mode.next.title
        bar.repeatButton.setIcon(mode.icon, current + "，" + action)
        bar.repeatButton.highlightedAction = mode != .off
    }

    func toggleAutoNext() {
        let enabled = !autoNext
        defaults.set(enabled, forKey: "autoNext")
        setRepeatMode(.off, feedback: enabled ? "自动播放下一项" : "播完当前项后停止")
    }

    func setRepeatMode(_ mode: RepeatMode, feedback: String? = nil) {
        defaults.set(mode.rawValue, forKey: "playback.repeat")
        if mode == .one && defaults.bool(forKey: "playback.shuffle") {
            defaults.set(false, forKey: "playback.shuffle")
            shuffle = ShuffleQueue()
            refreshAdvanced()
        }
        updatePlaybackOrder()
        ui.show(feedback ?? mode.title)
    }

    var trim: PlaybackTrim {
        guard !ui.audioOnly else { return PlaybackTrim(duration: duration, intro: 0, outro: 0) }
        return PlaybackTrim(duration: duration, intro: defaults.double(forKey: "playback.intro"),
                            outro: defaults.double(forKey: "playback.outro"))
    }

    func finishPlayback(skipped: Bool = false) {
        guard let active, loaded, !ended, loopEnd == nil else { return }
        ended = true
        library.markPlayed(active)
        ui.playlist.refresh(library)
        if repeatMode == .one || (repeatMode == .list && library.items.count == 1) {
            replay()
        } else if autoNext && adjacent(1, automatic: true) {
            return
        } else if skipped {
            pause(true)
            ui.show("已跳过片尾")
        }
    }

    func toggleStopTimer() {
        if let timer = stopTimer {
            timer.invalidate()
            stopTimer = nil
            ui.show("定时停止已取消")
            return
        }
        let minutes = max(1, defaults.integer(forKey: "playback.minutes"))
        let timer = Timer(timeInterval: TimeInterval(minutes * 60), repeats: false) { [weak self] _ in
            guard let self else { return }
            self.stopTimer = nil
            if self.active != nil { self.stop() }
            self.ui.show("已按时停止播放")
            self.refreshAdvanced()
        }
        stopTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        ui.show("\(minutes) 分钟后停止播放")
    }

    func togglePrivateSession() {
        invalidateFileScans()
        if !library.isPrivateSession { savePosition() }
        library.isPrivateSession.toggle()
        loadMarkers()
        clearJumpHistory()
        updateRecent()
        setRepresentedFile()
        ui.playlist.refresh(library)
        ui.show(library.isPrivateSession ? "已进入无痕播放" : "无痕播放已关闭")
    }

    func setRepresentedFile() {
        window.title = library.isPrivateSession ? "\(playerName) · 无痕播放" : active?.lastPathComponent ?? playerName
        window.representedURL = library.containsPrivateItems ? nil : active
    }

    func hidePlayer() {
        if loaded && !paused { pause(true) }
        NSApp.hide(nil)
    }
}
