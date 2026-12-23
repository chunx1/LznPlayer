import AppKit

extension DropIntegration {
    /// All paths belong to drop-integration.sh's disposable fixture directory.
    @MainActor static func checkVideoRotation(_ player: PlayerController, _ fixture: URL, _ other: URL) {
        let fm = FileManager.default
        let folder = fixture.deletingLastPathComponent()
        let movie = folder.appendingPathComponent("旋转 90.mp4")
        let changed = folder.appendingPathComponent("替换保护.mov")
        let alias = folder.appendingPathComponent("硬链接.mp4")
        let malformed = folder.appendingPathComponent("不完整.mp4")
        try! fm.copyItem(at: fixture, to: movie)
        try! fm.copyItem(at: fixture, to: changed)
        try! MarkerColor.yellow.apply(to: movie)
        let original = MotThumbnail.fileVersion(movie)
        let untouched = MotThumbnail.fileVersion(other)
        func loaded(_ file: URL) {
            wait("Could not load \(file.lastPathComponent)") {
                player.loaded && player.active == file && player.duration > 0 && player.bar.rotate.isEnabled
            }
            player.pause(true)
        }
        var topLeft: NSPoint {
            let frame = player.window.frame
            return NSPoint(x: frame.minX, y: frame.maxY)
        }
        func checkAngle(_ degrees: Int, anchoredAt anchor: NSPoint? = nil) {
            let ratio: CGFloat = degrees % 180 == 0 ? 16.0 / 9 : 9.0 / 16
            wait("Wrong video orientation or window aspect at \(degrees) degrees") {
                let video = player.ui.videoBounds
                return player.number("video-out-params/rotate", fallback: -1) == Double(degrees)
                    && abs(video.width - video.height * ratio) < 1.5
            }
            if let anchor { precondition(topLeft == anchor, "Window moved from \(anchor) to \(topLeft)") }
        }
        func expectRefusal(_ edit: VideoRotation) {
            let version = MotThumbnail.fileVersion(edit.file)
            do { try edit.save(); preconditionFailure("Unexpected rotation write") } catch { }
            precondition(MotThumbnail.fileVersion(edit.file) == version)
        }
        player.stop()
        player.resetTabs()
        player.library.replace([movie, other])
        player.loadCurrent()
        loaded(movie)
        let button = player.bar.rotate
        checkAngle(0)
        let anchor = topLeft
        let landscapeSize = player.window.frame.size
        button.performClick(nil)
        checkAngle(90, anchoredAt: anchor)
        precondition(button.highlightedAction && player.paused && MotThumbnail.fileVersion(movie) == original)
        player.perform(.rotate)
        checkAngle(180, anchoredAt: anchor)
        button.performClick(nil)
        checkAngle(270, anchoredAt: anchor)
        button.performClick(nil)
        checkAngle(0, anchoredAt: anchor)
        precondition(player.window.frame.size == landscapeSize)
        player.stop()
        precondition(player.rotationSaves.isEmpty && MotThumbnail.fileVersion(movie) == original)
        precondition(!button.isEnabled && !button.highlightedAction)

        player.playIndex(0)
        loaded(movie)
        button.performClick(nil)
        player.duplicateTab()
        player.selectTab(0)
        precondition(player.rotationSaves.isEmpty && player.videoRotation?.degrees == 90)
        player.closeTab(1)
        player.playIndex(1)
        // Reopen before the async completion reaches the main actor.
        player.playIndex(0)
        loaded(movie)
        checkAngle(90)
        precondition(MotThumbnail.fileVersion(movie) != original && player.number("video-rotate") == 0)
        precondition(player.rotationSaves.isEmpty && !button.highlightedAction)
        let after = URL(fileURLWithPath: movie.path)
        let color = try! after.resourceValues(forKeys: [.labelNumberKey]).labelNumber
        precondition(color == MarkerColor.yellow.labelNumber)

        // Switch between the saved portrait clip and an unrotated one. Each
        // new user position becomes the anchor, with or without the sidebar.
        let visible = player.window.screen!.visibleFrame
        for inset: CGFloat in [24, 48] {
            player.window.setFrameTopLeftPoint(NSPoint(x: visible.minX + inset, y: visible.maxY - inset))
            let moved = topLeft
            precondition(player.adjacent(1, automatic: true))
            loaded(other)
            checkAngle(0, anchoredAt: moved)
            player.playIndex(0)
            loaded(movie)
            checkAngle(90, anchoredAt: moved)
            player.openTab(at: 1)
            loaded(other)
            checkAngle(0, anchoredAt: moved)
            player.selectTab(0)
            loaded(movie)
            checkAngle(90, anchoredAt: moved)
            player.closeTab(1)
            player.togglePlaylist()
        }
        print("Top-left window anchor passed: rotation, automatic advance, return, tabs and both sidebar states")
        player.perform(.rotate)
        checkAngle(180)
        player.closeTab(0)
        wait("Closing last tab must flush the edit") { player.rotationSaves.isEmpty && player.active == nil }
        player.playIndex(1)
        loaded(other)
        checkAngle(0)
        precondition(MotThumbnail.fileVersion(other) == untouched)
        player.playIndex(0)
        loaded(movie)
        checkAngle(180)
        player.stop()

        var stale = VideoRotation(file: changed)
        stale.degrees = 90
        try! fm.removeItem(at: changed)
        try! fm.copyItem(at: other, to: changed)
        expectRefusal(stale)
        try! fm.linkItem(at: changed, to: alias)
        var linked = VideoRotation(file: changed)
        linked.degrees = 90
        expectRefusal(linked)
        let symlink = folder.appendingPathComponent("symlink.mp4")
        try! fm.createSymbolicLink(at: symlink, withDestinationURL: other)
        var viaLink = VideoRotation(file: symlink)
        viaLink.degrees = 90
        expectRefusal(viaLink)
        precondition(MotThumbnail.fileVersion(other) == untouched)
        try! Data("broken".utf8).write(to: malformed)
        var damaged = VideoRotation(file: malformed)
        damaged.degrees = 90
        expectRefusal(damaged)
        precondition(!(try! fm.contentsOfDirectory(atPath: folder.path)).contains { $0.hasPrefix(".lzn-rotate-") })
        let mkv = folder.appendingPathComponent("仅观看.mkv")
        let mkvOriginal = MotThumbnail.fileVersion(mkv)
        player.library.replace([mkv, other])
        player.loadCurrent()
        loaded(mkv)
        precondition(button.toolTip?.contains("仅本次播放") == true)
        button.performClick(nil)
        checkAngle(90)
        player.playIndex(1)
        loaded(other)
        checkAngle(0)
        precondition(player.rotationSaves.isEmpty && mkvOriginal == MotThumbnail.fileVersion(mkv))
        player.stop()
        print("Video rotation passed: button, four turns, rapid reopen, duplicate tabs, Finder tag, writeback, isolation and safe refusal")
    }
}

/// Run a real AppKit termination cycle in a disposable process, without invoking
/// the normal launch path that creates a visible window and restores a playlist.
@MainActor private final class RotationQuitDelegate: NSObject, NSApplicationDelegate {
    let player: PlayerController
    init(_ player: PlayerController) { self.player = player }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let result = player.applicationShouldTerminate(sender)
        precondition(result == .terminateLater && !player.rotationSaves.isEmpty)
        return result
    }
    func applicationWillTerminate(_ notification: Notification) {
        precondition(player.rotationSaves.isEmpty)
        player.applicationWillTerminate(notification)
    }
}

extension DropIntegration {
    @MainActor static func checkRotationOnQuit(_ player: PlayerController, _ movie: URL) {
        player.library.replace([movie])
        player.loadCurrent()
        wait("Quit test could not load mock video") { player.loaded && player.active == movie }
        player.bar.rotate.performClick(nil)
        precondition(player.videoRotation?.degrees == 90)
        let delegate = RotationQuitDelegate(player)
        NSApp.delegate = delegate
        DispatchQueue.global().asyncAfter(deadline: .now() + 15) { exit(124) }
        DispatchQueue.main.async { NSApp.terminate(nil) }
        withExtendedLifetime(delegate) { NSApp.run() }
    }
}
