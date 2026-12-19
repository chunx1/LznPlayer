import AppKit

/// Only the foreground tab owns the decoder. These snapshots never go to disk.
/// The file URL identifies the shared playlist item, not the tab (which may be a copy).
struct VideoTab {
    let file: URL
    var subtitles: [URL] = []
    var seconds: Double?
    var paused = false
    var speed = 1.0
    var loopStart: Double?
    var loopEnd: Double?
    var jumps = SeekHistory()
}

extension PlayerController {
    func connectTabs() {
        let bar = ui.tabBar
        bar.onSelect = { [weak self] in self?.selectTab($0) }
        bar.onClose = { [weak self] in self?.closeTab($0) }
        bar.onNew = { [weak self] in self?.duplicateTab() }
        bar.onDoubleClick = { [weak self] in self?.toggleFullScreen() }
        bar.onActivity = { [weak self] in self?.reveal() }
        ui.playlist.onOpenTab = { [weak self] in self?.openTab(at: $0) }
    }

    func refreshTabs() {
        ui.tabBar.update(titles: tabs.map { $0.file.lastPathComponent },
                         selected: selectedTab, canDuplicate: loaded)
        ui.needsLayout = true
    }

    func resetTabs() {
        tabs.removeAll()
        selectedTab = 0
        ui.showTabs(false)
        refreshTabs()
    }

    func setTabFile(_ file: URL, subtitles: [URL]) {
        let tab = VideoTab(file: file, subtitles: subtitles, speed: speed)
        if tabs.isEmpty { tabs.append(tab) }
        else { tabs[selectedTab] = tab }
    }

    func snapshotTab() {
        guard loaded, tabs.indices.contains(selectedTab), tabs[selectedTab].file == active else { return }
        tabs[selectedTab].seconds = max(0, currentPosition)
        tabs[selectedTab].paused = paused || ended
        tabs[selectedTab].speed = speed
        tabs[selectedTab].loopStart = loopStart
        tabs[selectedTab].loopEnd = loopEnd
        tabs[selectedTab].jumps = jumps
    }

    func duplicateTab() {
        guard loaded, tabs.indices.contains(selectedTab) else { return }
        replacementPending = false
        snapshotTab()
        // The copy starts on the exact displayed frame. Reuse the live player,
        // avoiding a new load, duplicate playlist rows or a gap in the audio.
        var copy = tabs[selectedTab]
        copy.jumps.clear()
        selectedTab += 1
        tabs.insert(copy, at: selectedTab)
        jumps.clear()
        cancelBurst()
        refreshTabs()
        refreshAdvanced()
        reveal()
    }

    func openTab(at index: Int) {
        guard library.items.indices.contains(index) else { return }
        let file = library.items[index]
        if loaded, active == file { duplicateTab(); return }
        if tabs.isEmpty { playIndex(index); return }
        snapshotTab()
        selectedTab += 1
        tabs.insert(VideoTab(file: file, speed: speed), at: selectedTab)
        activateTab()
    }

    func cycleTab(_ direction: Int) {
        guard tabs.count > 1 else { return }
        selectTab((selectedTab + tabs.count + direction) % tabs.count)
    }

    func selectTab(_ index: Int) {
        guard tabs.indices.contains(index), index != selectedTab || active == nil else { return }
        snapshotTab()
        selectedTab = index
        activateTab()
    }

    private func activateTab() {
        let tab = tabs[selectedTab]
        guard let index = library.items.firstIndex(of: tab.file) else { return }
        replacementPending = false
        library.select(index)
        jumps = tab.jumps
        if tab.file == active, loaded, tab.seconds != nil {
            cancelBurst()
            bar.seek.cancelTracking()
            clearLoop(silent: true)
            restoreTabPlayback()
            refreshTabs()
            refreshAdvanced()
            reveal()
        } else {
            loadCurrent(subtitles: tab.subtitles, restoringTab: tab.seconds != nil)
        }
    }

    func restoreTabPlayback() {
        guard tabs.indices.contains(selectedTab) else { return }
        let tab = tabs[selectedTab]
        guard tab.file == active, let seconds = tab.seconds else { return }
        if !paused { pause(true) }
        if tab.speed != speed { setSpeed(tab.speed) }
        let fps = number("container-fps")
        let last = max(0, duration - (fps > 0 ? 1 / fps : 0.01))
        seek(to: duration > 0 ? min(seconds, last) : seconds)
        if let a = tab.loopStart, a < duration {
            loopStart = a
            engine.setString("ab-loop-a", value: String(a))
            if let b = tab.loopEnd, b > a, b <= duration {
                loopEnd = b
                engine.setString("ab-loop-b", value: String(b))
            }
            bar.seek.range = (a / duration, loopEnd.map { $0 / duration })
        }
        pause(tab.paused)
    }

    func closeTab(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        if tabs.count == 1 {
            stop()
            library.deselect()
            ui.playlist.refresh(library)
            return
        }
        let wasActive = index == selectedTab
        tabs.remove(at: index)
        if index < selectedTab || selectedTab == tabs.count { selectedTab -= 1 }
        if wasActive { activateTab() }
        else { refreshTabs(); reveal() }
    }

    /// A playlist removal invalidates all copies of that file, even after a sort.
    func removePlaylistItem(_ index: Int) {
        guard library.items.indices.contains(index) else { return }
        let removed = library.items[index]
        let changing = active == removed
        let survivorsBefore = tabs.prefix(selectedTab).filter { $0.file != removed }.count
        tabs.removeAll { $0.file == removed }
        selectedTab = max(0, min(survivorsBefore, tabs.count - 1))
        library.remove(index)
        if changing && !tabs.isEmpty {
            activateTab()
        } else if changing {
            loadCurrent()
        } else {
            ui.playlist.refresh(library)
            refreshTabs()
            ui.showTabs(!tabs.isEmpty)
        }
        refreshAdvanced()
    }

    func clearJumpHistory() {
        jumps.clear()
        for index in tabs.indices { tabs[index].jumps.clear() }
    }
}
