import AppKit
import UniformTypeIdentifiers

/// Synthetic destination callbacks only. No system cursor events, drag session
/// or shared clipboard are involved.
private final class FileDrag: NSObject, NSDraggingInfo {
    var draggingDestinationWindow: NSWindow?
    var draggingLocation: NSPoint = .zero
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource: Any?
    var draggingSourceOperationMask: NSDragOperation = .copy
    var draggingSequenceNumber = 1
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 0
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?,
                                classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}

    func setFiles(_ files: [URL]) {
        draggingSequenceNumber += 1
        draggingPasteboard.clearContents()
        let entries = files.map { file -> NSPasteboardItem in
            let item = NSPasteboardItem()
            precondition(item.setString(file.absoluteString, forType: .fileURL))
            return item
        }
        precondition(draggingPasteboard.writeObjects(entries))
    }
}

@main enum DropIntegration {
    // Keep this fixture offscreen and use only fake handlers, including for the bulk action.
    @MainActor static func checkAssociationPage() {
        let target = URL(fileURLWithPath: "/mock/LznPlayer.app")
        let other = URL(fileURLWithPath: "/mock/Other.app")
        let video = MediaFormat.list(.video).compactMap(\.type)
        let audio = MediaFormat.list(.audio).compactMap(\.type)
        var assigned: [UTType] = [], attempts: [UTType] = []
        var interrupt: (() -> Void)?
        let service = MediaAssociations(app: target, lookup: { assigned.contains($0) ? target : other }) { _, type in
            attempts.append(type)
            if type == .avi && attempts.filter({ $0 == .avi }).count == 1 {
                throw CocoaError(.fileWriteNoPermission)
            }
            assigned.append(type)
            interrupt?()
            interrupt = nil
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 411, height: 264),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let page = DefaultPlayerPage(service: service)
        window.contentView = page
        page.refresh()
        page.focus()
        page.layoutSubtreeIfNeeded()
        let table = page.subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSTableView }.first!
        let buttons = page.subviews.compactMap { $0 as? NSButton }
        let all = buttons.first { $0.title == "全选视频" }!
        let apply = buttons.first { $0.title == "一键设为默认" }!
        precondition(window.firstResponder === table && table.selectedRow == 0)
        precondition(all.state == .on && apply.isEnabled && table.numberOfRows == MediaFormat.list(.video).count)
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
            let characters = code == 0 ? "a" : ""
            let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
            precondition(table.performKeyEquivalent(with: key))
        }
        key(0, .command)
        precondition(all.state == .off && !apply.isEnabled)
        all.performClick(nil)
        precondition(all.state == .on && apply.isEnabled)
        page.focus()
        key(125)
        precondition(table.selectedRow == 1)
        key(126)
        key(49) // Exclude MP4.
        page.refresh()
        precondition(all.state == .mixed)
        key(124)
        precondition(all.title == "全选音频" && all.state == .on && table.numberOfRows == MediaFormat.list(.audio).count)
        key(49) // Independently exclude MP3.
        key(123)
        precondition(all.state == .mixed && attempts.isEmpty)

        let selected = video.filter { $0 != .mpeg4Movie }
        key(36, .command)
        wait("retry failed video") { apply.title == "重试未设置项" && apply.isEnabled }
        precondition(attempts == selected)
        apply.performClick(nil)
        wait("retry only AVI") { assigned.count == selected.count && !apply.isEnabled }
        precondition(attempts == selected + [.avi] && all.state == .off)
        all.performClick(nil)
        apply.performClick(nil)
        wait("finish videos") { apply.isHidden }
        precondition(assigned.last == .mpeg4Movie && Set(assigned) == Set(video))
        precondition(page.subviews.contains {
            !$0.isHidden && ($0 as? NSTextField)?.stringValue == "已是默认视频播放器"
        })

        page.focus()
        key(124)
        precondition(all.state == .mixed && !apply.isHidden && apply.isEnabled)
        let selectedAudio = audio.filter { $0 != .mp3 }
        interrupt = { key(53) }
        key(36, .command)
        wait("stop after first audio type") { apply.title == "继续设置" && apply.isEnabled }
        precondition(assigned.count == video.count + 1 && assigned.last == selectedAudio.first)
        page.refresh()
        apply.performClick(nil)
        wait("resume selected audio") { assigned.count == video.count + selectedAudio.count && !apply.isEnabled }
        precondition(Array(attempts.dropFirst(video.count + 1)) == selectedAudio)
        print("Default player page passed (independent selections, refresh, retry, stop and resume)")
    }

    @MainActor static func wait(_ message: String, until ready: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: 6)
        while !ready() {
            precondition(deadline.timeIntervalSinceNow > 0, message)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    @MainActor static func main() {
        precondition(Bundle.main.bundleIdentifier == nil && ProcessInfo.processInfo.processName.hasPrefix("MotDropTests-"))
        let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).standardizedFileURL
        func file(_ name: String) -> URL { dir.appendingPathComponent(name, isDirectory: false) }
        let primary = file("主视频.mp4"), side = file("侧栏.mp4"), extra = file("追加.mp4")
        let replacement = file("替换.mp4"), subtitle = file("手动.srt")
        let folder = dir.appendingPathComponent("队列", isDirectory: true)
        let episode2 = file("队列/第 2 集.mp4"), episode10 = file("队列/第 10 集.mp4")

        // No application delegate, applicationDidFinishLaunching or window ordering.
        let app = NSApplication.shared
        _ = app.setActivationPolicy(.prohibited)
        precondition(app.activationPolicy() == .prohibited)
        checkAssociationPage()
        let defaults = UserDefaults.standard
        defaults.register(defaults: AdvancedMedia.defaults)
        defaults.register(defaults: SubtitleOptions.defaults)
        defaults.register(defaults: ["remember": false, "playlist.persist": false, "siblings": false,
                                     "subtitle.autoMatch": false, "autoNext": false])
        let player = PlayerController()
        let surface = player.ui
        let engine = player.engine
        let window = PlayerWindow(contentRect: surface.frame, styleMask: .borderless, backing: .buffered, defer: false)
        player.window = window
        window.contentView = surface
        AdvancedPanel.register(sections: player.advancedSections(), defaults: defaults)
        precondition(player.advancedSections().map(\.id) == [
            "playback", "video", "audio", "subtitles", "window", "playlist", "capture", "privacy", "performance",
            "associations"
        ])
        player.applyWindowStyle()
        precondition(window.styleMask.contains(.titled))
        surface.layoutSubtreeIfNeeded()
        player.connectUI()
        let appMenu = player.menu(.app)
        let associations = appMenu.item(withTitle: "默认播放器…")
        precondition(associations?.keyEquivalent == "," && associations?.keyEquivalentModifierMask == [.command, .option])
        precondition(player.menu(.preferences).item(withTitle: "默认播放器…") != nil)
        precondition(player.menu(.playlistSettings).item(withTitle: "默认播放器…") != nil)
        precondition(surface.welcome.defaultPlayer.action != nil && surface.welcome.onDefaultPlayer != nil)
        // The welcome screen can restore a compact window from a previous video.
        let welcome = Welcome(frame: NSRect(x: 0, y: 0, width: 300, height: 210))
        var requested = false
        welcome.onDefaultPlayer = { requested = true }
        welcome.layoutSubtreeIfNeeded()
        let entry = welcome.defaultPlayer.frame
        precondition(welcome.bounds.contains(entry) && entry.maxY <= welcome.open.frame.minY)
        precondition(welcome.hitTest(NSPoint(x: entry.midX, y: entry.midY)) === welcome.defaultPlayer)
        welcome.defaultPlayer.performClick(nil)
        precondition(requested)
        precondition(surface.welcome.title.stringValue == "LznPlayer" && appMenu.title == "LznPlayer")
        for title in ["关于 LznPlayer", "隐藏 LznPlayer", "退出 LznPlayer"] {
            precondition(appMenu.item(withTitle: title) != nil)
        }
        // Inspect routing without opening a browser, filing a report or sending mail.
        let feedback = AboutPanel.feedbackURL
        let parts = URLComponents(url: feedback, resolvingAgainstBaseURL: false)!
        precondition(parts.scheme == "https" && parts.host == "github.com")
        precondition(parts.path == "/chunx1/LznPlayer/issues/new")
        precondition(parts.queryItems?.map(\.name) == ["body"])
        let draft = parts.queryItems!.first!.value!
        precondition(draft.contains("问题或建议") && draft.contains("LznPlayer") &&
                     !draft.contains(NSHomeDirectory()) && !draft.contains("file://"))
        var opened: [URL] = []
        player.openFeedbackPage = { opened.append($0); return true }
        for kind in [MenuKind.help, .context] {
            let menu = player.menu(kind)
            let issue = menu.item(withTitle: "在 GitHub 提交反馈…")!
            precondition(issue.isEnabled && issue.action != nil && issue.keyEquivalent == "i")
            precondition(issue.keyEquivalentModifierMask == [.command, .option])
            precondition(issue.toolTip == AboutPanel.feedbackHint)
            menu.performActionForItem(at: menu.index(of: issue))
        }
        let shortcut = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .option],
                                        timestamp: 0, windowNumber: 0, context: nil, characters: "i",
                                        charactersIgnoringModifiers: "i", isARepeat: false, keyCode: 34)!
        precondition(player.handleKey(shortcut))
        precondition(opened == [feedback, feedback, feedback])
        precondition(player.menu(.help).item(withTitle: "联系作者…") != nil)
        let about = player.aboutPanel.window!.contentView!
        let fields = about.subviews.compactMap { $0 as? NSTextField }
        let links = fields.filter(\.isSelectable).compactMap { field -> URL? in
            precondition(about.bounds.contains(field.frame))
            return field.attributedStringValue.attribute(.link, at: 0, effectiveRange: nil) as? URL
        }
        precondition(links.map(\.absoluteString).sorted() == [
            "https://github.com/chunx1",
            "https://github.com/chunx1/LznPlayer/blob/main/docs/DISTRIBUTION.md",
            feedback.absoluteString, "mailto:lznsupport@comprehensiveworld.store"
        ])
        precondition(fields.contains { $0.stringValue == AboutPanel.support && $0.isSelectable })
        player.setRepresentedFile()
        precondition(window.title == "LznPlayer")
        precondition(!window.isVisible && !player.library.persistsQueue && !defaults.bool(forKey: "remember"))
        var loads = 0
        engine.eventHandler = { [weak player] event, detail in
            if event == "file-loaded" { loads += 1 }
            player?.event(event, detail)
        }
        player.ready = engine.start()
        precondition(player.ready && engine.setString("ao", value: "null") && engine.setString("mute", value: "yes"))
        if CommandLine.arguments.contains("--rotate-and-quit") {
            checkRotationOnQuit(player, file("退出保存.mp4"))
            preconditionFailure("App returned without terminating")
        }
        let drag = FileDrag()
        drag.draggingDestinationWindow = window
        defer {
            drag.draggingPasteboard.releaseGlobally()
            surface.playlist.setOpen(false)
            engine.eventHandler = nil
            engine.shutdown()
        }

        var routes: [DropTarget] = []
        let handler = surface.onDrop!
        surface.onDrop = { files, target in
            routes.append(target)
            handler(files, target)
        }
        func location(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            surface.convert(NSPoint(x: x, y: y), to: nil)
        }
        var upper: NSPoint { location(surface.videoBounds.midX, surface.videoBounds.midY + 50) }
        var lower: NSPoint { location(surface.videoBounds.midX, surface.videoBounds.midY - 50) }
        func drop(_ files: [URL], at point: NSPoint, expecting target: DropTarget) {
            let prior = routes.count
            drag.setFiles(files)
            drag.draggingLocation = target == .play ? lower : upper
            precondition(surface.draggingEntered(drag) == .copy && !surface.dropOverlay.isHidden)
            drag.draggingLocation = point
            precondition(surface.draggingUpdated(drag) == .copy)
            precondition(surface.performDragOperation(drag))
            precondition(routes.count == prior + 1 && routes.last == target)
            precondition(surface.dropOverlay.isHidden && !surface.performDragOperation(drag))
            surface.concludeDragOperation(drag)
        }

        drag.setFiles([file("队列/忽略.txt")])
        precondition(surface.draggingEntered(drag).isEmpty && surface.dropOverlay.isHidden)
        drag.setFiles([primary])
        drag.draggingLocation = upper
        precondition(surface.draggingEntered(drag) == .copy)
        surface.draggingExited(drag)
        precondition(!surface.performDragOperation(drag) && surface.dropOverlay.isHidden && routes.isEmpty)

        drop([folder], at: lower, expecting: .append)
        wait("Lower drop should only enqueue, in natural order") { player.library.items == [episode2, episode10] }
        precondition(player.active == nil && player.library.current == nil && !player.loaded && loads == 0)
        precondition(!surface.sidebar.isHidden && surface.sidebarWidth > 0)
        let blankClick = NSEvent.mouseEvent(with: .rightMouseDown, location: lower, modifierFlags: [],
                                            timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                            eventNumber: 0, clickCount: 1, pressure: 1)!
        let pendingMenu = surface.playlist.menu(for: blankClick)!
        let addPending = pendingMenu.item(withTitle: "添加当前目录的所有视频")!
        precondition(addPending.isEnabled && addPending.image != nil)
        pendingMenu.performActionForItem(at: pendingMenu.index(of: addPending))
        wait("Pending queue should recognize its folder") { surface.toastText.stringValue == "该目录的视频已全部在播放列表中" }
        precondition(player.library.current == nil && player.active == nil && loads == 0)
        drop([primary], at: upper, expecting: .play)
        wait("Upper drop should play and replace, even with --start-paused") {
            player.loaded && engine.getString("pause") == "no" && engine.getDouble("time-pos") > 0.04
        }
        precondition(player.library.items == [primary] && player.active == primary && loads == 1)
        precondition(engine.getString("path") == primary.path)
        player.pause(true)
        player.seek(to: 2)
        wait("Could not establish a paused position") {
            engine.getString("pause") == "yes" && abs(engine.getDouble("time-pos") - 2) < 0.05
        }

        // A second append dispatched before the first scan finishes must not
        // cancel it. Even the upper part of the sidebar means append.
        drop([folder], at: lower, expecting: .append)
        let sidebarTop = location(surface.videoBounds.maxX + 12, surface.videoBounds.maxY - 30)
        drop([side, primary], at: sidebarTop, expecting: .append)
        wait("Consecutive lower/side drops lost, reordered or duplicated a file") {
            player.library.items == [primary, episode2, episode10, side]
        }
        precondition(player.active == primary && player.library.current == primary && player.paused && loads == 1)
        precondition(engine.getString("pause") == "yes" && abs(engine.getDouble("time-pos") - 2) < 0.05)

        // The list's private row marker must never become an external video drop.
        let panel = surface.playlist
        let scroll = panel.subviews.compactMap { $0 as? NSScrollView }.first!
        let table = scroll.documentView as! NSTableView
        func checkDirectory(_ row: Int, file: URL) {
            surface.layoutSubtreeIfNeeded()
            let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true)!
            cell.layoutSubtreeIfNeeded()
            let labels = cell.subviews.compactMap { $0 as? NSTextField }
            let caption = labels.first { $0.stringValue == "文件地址" }!
            let path = file.deletingLastPathComponent().path
            let directory = labels.first { $0.stringValue == (path as NSString).abbreviatingWithTildeInPath }!
            precondition(directory.toolTip == path && directory.maximumNumberOfLines == 1)
            precondition(directory.lineBreakMode == .byTruncatingMiddle && directory.frame.width > 0)
            precondition(caption.frame.width > 0 && caption.frame.maxX <= directory.frame.minX)
        }
        func contextMenu(at point: NSPoint) -> NSMenu {
            let click = NSEvent.mouseEvent(with: .rightMouseDown, location: table.convert(point, to: nil),
                                           modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                           clickCount: 1, pressure: 1)!
            return table.menu(for: click)!
        }
        checkDirectory(0, file: primary)
        checkDirectory(1, file: episode2)
        precondition(table.action == nil && table.doubleAction != nil && table.target === panel)
        table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        precondition(player.library.current == primary && player.paused && loads == 1)
        let title = PlayerAction.revealFile.title
        let row = table.rect(ofRow: 1)
        let item = contextMenu(at: NSPoint(x: row.midX, y: row.midY)).item(withTitle: title)!
        precondition(item.representedObject as? URL == episode2)
        precondition(contextMenu(at: NSPoint(x: row.midX, y: -1)).item(withTitle: title) == nil)

        let rowMarker = panel.tableView(table, pasteboardWriterForRow: 0)!
        drag.draggingPasteboard.clearContents()
        precondition(drag.draggingPasteboard.writeObjects([rowMarker]))
        drag.draggingSource = table
        drag.draggingSourceOperationMask = .move
        precondition(surface.draggingEntered(drag).isEmpty && surface.dropOverlay.isHidden)
        precondition(panel.tableView(table, validateDrop: drag, proposedRow: 4, proposedDropOperation: .above) == .move)
        precondition(panel.tableView(table, acceptDrop: drag, row: 4, dropOperation: .above))
        precondition(player.library.items == [episode2, episode10, side, primary] && player.library.current == primary)
        checkDirectory(0, file: episode2)
        precondition(table.selectedRow == 0, "Selection must follow the URL across reordering")
        // Reorder while the menu is open. Capture the Finder request without
        // opening any real windows or revealing the user's own media.
        let originalReveal = panel.onRevealFile
        var revealed: URL?
        panel.onRevealFile = { revealed = $0 }
        precondition(app.sendAction(item.action!, to: item.target, from: item))
        precondition(revealed == episode2 && player.active == primary && player.paused && loads == 1)
        panel.onRevealFile = originalReveal
        panel.onRevealFile?(file("未连接的磁盘/缺失.mp4"))
        wait("Missing files should show a message without changing playback") {
            !surface.toast.isHidden && surface.toastText.stringValue.contains("找不到文件")
        }
        precondition(player.active == primary && player.paused && loads == 1)
        drag.draggingSource = nil
        drag.draggingSourceOperationMask = .copy

        drop([subtitle], at: lower, expecting: .subtitle)
        wait("Subtitle-only drop did not attach to the current video") { engine.getDouble("track-list/count") > 1 }
        precondition(player.library.items.count == 4 && player.active == primary && player.paused)
        player.pause(false)
        drop([extra], at: lower, expecting: .append)
        wait("Appending during playback should preserve playback") {
            player.library.items.last == extra && engine.getDouble("time-pos") > 2.1
        }
        precondition(player.active == primary && !player.paused && loads == 1)

        func addDirectory(at point: NSPoint) {
            let menu = contextMenu(at: point)
            let action = menu.item(withTitle: "添加当前目录的所有视频")!
            precondition(action.isEnabled)
            menu.performActionForItem(at: menu.index(of: action))
        }
        // The selection is in a subfolder. A blank-space click uses the playing
        // file's directory and must leave the missing nested episode out.
        player.removePlaylistItem(1)
        let before = player.library.items
        precondition(before == [episode2, side, primary, extra] && table.selectedRow == 0)
        addDirectory(at: NSPoint(x: row.midX, y: -1))
        wait("Blank-space directory command missed the playing folder") { player.library.items.contains(replacement) }
        let expanded = player.library.items
        precondition(expanded.prefix(before.count).elementsEqual(before) && expanded.count == before.count + 3)
        precondition(Set(expanded.suffix(3)) == [replacement, file("完整时间轴.mp4"), file("仅观看.mkv")])
        precondition(player.active == primary && !player.paused && loads == 1)

        // Right-clicking a specific row overrides both selection and playback.
        player.pause(true)
        wait("Could not pause before adding the row's directory") { engine.getString("pause") == "yes" }
        let position = engine.getDouble("time-pos")
        table.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
        let episodePoint = NSPoint(x: row.midX, y: table.rect(ofRow: 0).midY)
        addDirectory(at: episodePoint)
        wait("Row command missed the episode folder") { player.library.items == expanded + [episode10] }
        addDirectory(at: episodePoint)
        wait("Duplicate folder feedback missing") { surface.toastText.stringValue == "该目录的视频已全部在播放列表中" }
        precondition(player.library.items == expanded + [episode10] && table.selectedRow == 2)
        precondition(player.library.current == primary && player.active == primary && player.paused && loads == 1)
        precondition(abs(engine.getDouble("time-pos") - position) < 0.05)
        print("Playlist folder passed: blank space, row, nonrecursive append, deduplication and playback state")

        drop([replacement], at: location(surface.videoBounds.midX, surface.videoBounds.midY), expecting: .play)
        wait("Midline drop should replace the queue and play") {
            player.loaded && player.active == replacement && engine.getDouble("time-pos") > 0.04
        }
        precondition(player.library.items == [replacement] && !player.paused && loads == 2)
        precondition(!window.isVisible && !app.isActive)
        print("Drop integration passed: cancel, lower enqueue, upper play, sidebar, reorder, subtitles and replacement")

        defaults.set(true, forKey: "window.pauseOnMinimize")
        player.windowDidMiniaturize(Notification(name: NSWindow.didMiniaturizeNotification, object: window))
        precondition(player.paused)
        player.seek(to: 1.5)
        for _ in 0..<6 { player.jump(1) }
        wait("Rapid nudges must settle on accumulated target") {
            player.settleTimer == nil && abs(engine.getDouble("time-pos") - 7.5) < 0.03
        }
        player.scrub(0.25, false)
        wait("Holding the slider should refine to a frame") {
            player.settleTimer == nil && abs(engine.getDouble("time-pos") - 5) < 0.03
        }
        player.scrub(0.25, true)
        precondition(player.paused && !player.pacing.dragging)
        player.scrub(0.33, false)
        player.scrub(0.35, true)
        wait("A quick click must be precise") { abs(engine.getDouble("time-pos") - 7) < 0.03 }
        precondition(player.paused && player.settleTimer == nil)
        let startFrame = window.frame
        player.applyAdvanced("window.mini")
        precondition(surface.miniMode && surface.sidebar.isHidden && !window.styleMask.contains(.titled))
        player.reveal()
        surface.layoutSubtreeIfNeeded()
        precondition(surface.tabBar.isHidden && engine.frame == surface.bounds)
        player.applyAdvanced("window.mini")
        precondition(!surface.miniMode && !surface.sidebar.isHidden && window.styleMask.contains(.titled))
        precondition(window.frame == startFrame && player.paused && player.active == replacement && loads == 2)
        player.toggleInfo()
        player.toggleMiniPlayer()
        precondition(surface.miniMode && surface.info.isHidden)
        player.toggleInfo()
        precondition(!surface.miniMode && !surface.info.isHidden && !surface.sidebar.isHidden)
        surface.show("播放速度  1.5×")
        surface.layoutSubtreeIfNeeded()
        precondition(!surface.info.frame.intersects(surface.toast.frame))
        player.toggleInfo()
        precondition(surface.info.isHidden)
        defaults.set(true, forKey: "window.borderless")
        player.applyAdvanced("window.borderless")
        precondition(!window.styleMask.contains(.titled))
        defaults.removeObject(forKey: "window.borderless")
        player.applyAdvanced("reset.window")
        precondition(window.styleMask.contains(.titled))

        defaults.set(2, forKey: "capture.count")
        defaults.set(0.25, forKey: "capture.interval")
        player.startBurst(in: dir)
        precondition(player.captureTimer != nil)
        player.pause(false)
        wait("Burst did not finish") { player.captureTimer == nil }
        let images = try! FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "png" }
        precondition(images.count == 2 && images.allSatisfy { NSImage(contentsOf: $0) != nil })
        player.applyAdvanced("playback.timer")
        precondition(player.stopTimer != nil)
        player.stopTimer?.fire()
        precondition(player.stopTimer == nil && player.active == nil && !window.isVisible && !app.isActive)
        print("Advanced controls passed: minimize, floating player, restore, borderless, PNG burst and stop timer")
        checkPlaybackHistory(player, primary, side, extra)
        checkTabs(player, primary, side, extra)
        checkTimelineGestures(player, file("完整时间轴.mp4"))
        checkPreviewLayout(player, primary)
        checkControlBar(player, primary, side)
        checkPlaybackIndicator(player, primary)
        checkPlaylistClicks(player, primary, side)
        checkPlaybackOrder(player, primary, side)
        checkClipMarkers(player, primary, side)
        checkVideoRotation(player, primary, side)
        checkPlaylistTrash(player, primary)
        precondition(!window.isVisible && !app.isActive)
    }
}
