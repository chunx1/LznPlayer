import AppKit

extension DropIntegration {
    /// Uses the isolated process, generated media and hidden window in drop-integration.sh.
    @MainActor static func checkPlaybackHistory(_ player: PlayerController, _ a: URL, _ b: URL, _ c: URL) {
        let defaults = player.defaults, library = player.library, engine = player.engine
        for key in ["remember", "playlist.persist", "resume"] { defaults.set(true, forKey: key) }
        func loaded(_ file: URL) {
            wait("File did not load") { player.loaded && player.active == file && player.duration > 0 }
            player.pause(true)
        }
        func seek(_ seconds: Double) {
            player.seek(to: seconds)
            wait("Seek did not settle") {
                abs(engine.getDouble("time-pos") - seconds) < 0.03 && engine.getString("seeking") == "no"
            }
        }
        func checkClearedDiskState() {
            // Trigger the same writes that a periodic save or shutdown would attempt.
            player.savePosition()
            library.savePlaylist()
            let reopened = MediaLibrary(defaults: defaults)
            precondition(!reopened.restorePlaylist() && reopened.recent.isEmpty && reopened.playedPaths.isEmpty)
            precondition(reopened.resumePosition(for: a) == nil && reopened.resumePosition(for: b) == nil)
            precondition(reopened.playlistNames == ["保留"] && defaults.bool(forKey: "remember"))
            precondition([a, b, c].allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        }
        player.open([a, b])
        loaded(a)
        seek(5)
        player.savePosition()
        for _ in 0..<3 { player.jump(1) }
        player.playIndex(1)
        loaded(b)
        precondition(abs((library.resumePosition(for: a) ?? 0) - 8) < 0.03)
        seek(3)
        player.markLoop(start: true)
        seek(5)
        player.markLoop(start: false)
        player.scrub(0.2, true)
        precondition(player.loopStart != nil && player.loopEnd != nil)
        player.scrub(0.75, true)
        precondition(player.loopStart == nil && player.loopEnd == nil)
        precondition(engine.getString("ab-loop-a") == "no" && engine.getString("ab-loop-b") == "no")
        player.open([c], adding: true)
        player.seekFromPlaylist(b, fraction: 0.4)
        wait("A thumbnail seek must not cancel an append") {
            library.items == [a, b, c] && abs(engine.getDouble("time-pos") - 8) < 0.03
        }
        player.savePosition()
        library.markPlayed(a)
        precondition(library.savePlaylist(named: "保留"))
        let alert = player.historyClearAlert()
        precondition(alert.buttons.map(\.title) == ["取消", "仅清除记录", "清除记录并清空列表"])
        player.handleHistoryChoice(.alertFirstButtonReturn)
        precondition(MediaLibrary(defaults: defaults).restorePlaylist() && library.recent.first == b)
        precondition(library.playedPaths.contains(a.path) && library.resumePosition(for: b) != nil)

        player.open([c]) // This replacement is still queued when the history is cleared.
        player.handleHistoryChoice(.alertSecondButtonReturn)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        precondition(library.items == [a, b, c] && library.current == b && player.active == b)
        precondition(player.loaded && player.paused && abs(engine.getDouble("time-pos") - 8) < 0.03)
        checkClearedDiskState()
        precondition(player.menu(.recent).item(withTitle: "清除播放记忆…")?.isEnabled == true)
        player.pause(false)
        player.addFolderVideos(for: b) // A pending folder scan must not repopulate cleared history.
        player.handleHistoryChoice(.alertSecondButtonReturn)
        wait("Clearing only history unexpectedly paused the video") {
            engine.getDouble("time-pos") > 8.1 && !player.paused && player.active == b
        }
        checkClearedDiskState()

        player.open([a])
        loaded(a)
        player.togglePrivateSession()
        player.open([c])
        player.togglePrivateSession()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        let normal = MediaLibrary(defaults: defaults)
        precondition(normal.restorePlaylist() && normal.items == [a] && normal.recent == [a])
        player.open([b, a])
        loaded(b)
        precondition(!library.containsPrivateItems)
        player.pause(false)
        wait("Playback did not restart") { engine.getDouble("time-pos") > 0.1 }
        player.open([c], adding: true)
        player.handleHistoryChoice(.alertThirdButtonReturn)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        precondition(player.active == nil && player.paused && !player.loaded && engine.getString("idle-active") == "yes")
        precondition(library.items.isEmpty && library.current == nil && !player.ui.welcome.isHidden)
        precondition(player.window.representedURL == nil && player.tabs.isEmpty && player.ui.tabBar.isHidden)
        checkClearedDiskState()
        player.ui.playlist.openPlaylist(named: "保留")
        loaded(b)
        precondition(library.items == [a, b, c] && library.recent == [b])
        player.stop()
        print("Playback regression passed: rapid seek, A–B, append, private scans and all history choices")
    }
}
