import AppKit

extension DropIntegration {
    @MainActor static func checkTabs(_ player: PlayerController, _ a: URL, _ b: URL, _ c: URL) {
        let engine = player.engine, library = player.library, ui = player.ui
        let window = player.window!
        let defaults = player.defaults
        func checkViewport(tabsVisible: Bool) {
            ui.layoutSubtreeIfNeeded()
            let view = engine.frame
            precondition(ui.tabBar.isHidden == !tabsVisible)
            precondition(view.origin == ui.bounds.origin && view.width == ui.bounds.width - ui.sidebarWidth)
            if tabsVisible {
                precondition(ui.tabBar.frame.maxY == ui.bounds.maxY && ui.tabBar.frame.maxX == view.maxX)
                precondition(view.maxY == ui.tabBar.frame.minY && !view.intersects(ui.tabBar.frame))
            } else {
                precondition(view.maxY == ui.bounds.maxY)
            }
        }
        func loaded(_ file: URL, at seconds: Double? = nil) {
            wait("Expected the tab's own file, position and playback state") {
                guard player.loaded, player.active == file, player.duration > 0 else { return false }
                guard let seconds else { return true }
                return abs(engine.getDouble("time-pos") - seconds) < 0.035 && player.paused
            }
        }
        func seek(_ target: Double) {
            player.pause(true)
            player.seek(to: target)
            loaded(player.active!, at: target)
        }
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint, clicks: Int) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: ui.convert(point, to: nil), modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        }
        player.open([a, b])
        loaded(a)
        seek(4)
        checkViewport(tabsVisible: true)
        precondition(player.tabs.count == 1 && !ui.sidebar.isHidden)
        precondition(defaults.bool(forKey: "window.fitVideo") && defaults.bool(forKey: "window.lockAspect"))
        wait("Window did not fit 16:9 with the playlist docked") {
            abs(ui.videoBounds.width - ui.videoBounds.height * 16 / 9) < 1.5
        }
        let proposal = NSSize(width: window.frame.width - 120, height: window.frame.height)
        let size = player.windowWillResize(window, to: proposal)
        precondition(abs(size.width - PlaylistGeometry.sidebarWidth(in: size.width) - size.height * 16 / 9) < 1.5)
        // Simulate a native bottom drag ending after mouseUp, with only
        // height applied to the window before the end notification.
        let start = window.frame
        let bottom = VideoResizeDrag(frame: start, point: NSPoint(x: start.width / 2, y: 1))!
        player.videoWindowSizing.live = .init(start: start, drag: bottom)
        let request = NSSize(width: start.width, height: start.height - 45)
        let result = player.windowWillResize(window, to: request)
        var partial = start
        partial.origin.y += start.height - result.height
        partial.size.height = result.height
        window.setFrame(partial, display: false)
        precondition(player.windowWillResize(window, to: request) == result)
        player.windowDidEndLiveResize(Notification(name: NSWindow.didEndLiveResizeNotification, object: window))
        precondition(player.videoWindowSizing.live == nil && abs(window.frame.maxY - start.maxY) < 1)
        precondition(abs(window.frame.width - result.width) < 1 && abs(window.frame.height - result.height) < 1)
        checkViewport(tabsVisible: true)
        window.setFrame(start, display: false)
        ui.layoutSubtreeIfNeeded()
        defaults.set(false, forKey: "window.lockAspect")
        player.applyAdvanced("window.lockAspect")
        precondition(player.windowWillResize(window, to: proposal) == proposal)
        defaults.removeObject(forKey: "window.lockAspect")
        player.applyAdvanced("window.lockAspect")

        let center = NSPoint(x: ui.videoBounds.midX, y: ui.videoBounds.midY)
        func clickButton(_ target: ActionButton) {
            ui.layoutSubtreeIfNeeded()
            let point = target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), to: ui)
            window.sendEvent(mouse(.leftMouseDown, point, clicks: 1))
            window.sendEvent(mouse(.leftMouseUp, point, clicks: 1))
        }
        ui.mouseDown(with: mouse(.leftMouseDown, center, clicks: 1))
        ui.mouseUp(with: mouse(.leftMouseUp, center, clicks: 1))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: NSEvent.doubleClickInterval + 0.06))
        precondition(player.paused)
        ui.mouseDown(with: mouse(.leftMouseDown, center, clicks: 2))
        precondition(!player.paused)
        seek(4)
        var requests = 0
        let originalAction = ui.tabBar.onDoubleClick
        ui.tabBar.onDoubleClick = { requests += 1 }
        let top = NSPoint(x: ui.videoBounds.maxX - 6, y: ui.videoBounds.maxY - 14)
        window.sendEvent(mouse(.leftMouseDown, top, clicks: 2))
        precondition(requests == 1 && player.paused)
        ui.tabBar.onDoubleClick = originalAction
        // Paused playback keeps its controls when only the tabs time out.
        for sidebarOpen in [true, false] {
            precondition(!ui.sidebar.isHidden == sidebarOpen)
            checkViewport(tabsVisible: true)
            let frame = window.frame, controls = ui.controls.frame
            ui.showTabs(false)
            checkViewport(tabsVisible: false)
            precondition(ui.controlsVisible && ui.controls.frame == controls && window.frame == frame)
            player.reveal()
            player.reveal()
            checkViewport(tabsVisible: true)
            precondition(ui.controls.frame == controls && window.frame == frame)
            precondition(player.paused && abs(engine.getDouble("time-pos") - 4) < 0.035)
            player.togglePlaylist()
        }

        player.markLoop(start: true)
        seek(7)
        player.markLoop(start: false)
        seek(5)
        player.setSpeed(1.5)
        let plus = ui.tabBar.subviews.compactMap { $0 as? ActionButton }.first { $0.toolTip?.contains("新标签页") == true }!
        clickButton(plus)
        checkViewport(tabsVisible: true)
        precondition(player.tabs.count == 2 && player.selectedTab == 1 && library.items == [a, b])
        loaded(a, at: 5)
        player.setSpeed(1)
        seek(12)
        precondition(player.loopEnd == nil)
        player.perform(.previousTab)
        loaded(a, at: 5)
        precondition(player.speed == 1.5 && player.loopStart != nil && player.loopEnd != nil)
        player.perform(.nextTab)
        loaded(a, at: 12)
        precondition(player.speed == 1 && player.loopEnd == nil)
        let subtitle = a.deletingLastPathComponent().appendingPathComponent("手动.srt")
        player.open([subtitle])
        precondition(player.tabs[1].subtitles == [subtitle])

        ui.playlist.onOpenTab?(1)
        loaded(b)
        seek(10)
        ui.playlist.onMove?(1, 0)
        precondition(library.items == [b, a] && player.tabs.count == 3)
        player.selectTab(0)
        loaded(a, at: 5)
        precondition(library.current == a && library.currentIndex == 1)
        player.selectTab(2)
        loaded(b, at: 10)
        player.closeTab(0)
        precondition(player.selectedTab == 1 && player.active == b && player.tabs.count == 2)
        ui.tabBar.onClose?(1)
        loaded(a, at: 12)
        wait("A manual subtitle was lost when returning to its tab") { engine.getDouble("track-list/count") == 2 }
        precondition(library.items == [b, a] && player.tabs.count == 1)
        player.duplicateTab()
        player.open([c])
        loaded(c)
        seek(3)
        precondition(library.items == [b, a, c] && player.tabs.count == 2)
        ui.playlist.onRemove?(2)
        loaded(a, at: 12)
        precondition(player.tabs.count == 1 && library.current == a)
        player.closeTab(0)
        precondition(player.tabs.isEmpty && player.active == nil && ui.tabBar.isHidden && !ui.welcome.isHidden)
        checkViewport(tabsVisible: false)
        precondition(library.items == [b, a] && library.current == nil)

        player.openTab(at: 0)
        loaded(b)
        player.duplicateTab()
        player.handleHistoryChoice(.alertSecondButtonReturn)
        precondition(player.tabs.count == 2 && !library.items.isEmpty)
        player.handleHistoryChoice(.alertThirdButtonReturn)
        precondition(player.tabs.isEmpty && library.items.isEmpty && player.active == nil && ui.tabBar.isHidden)
        print("Tabs passed: viewport with and without sidebar, gesture routing, aspect lock, copied positions, rates, loops, shared queue, close and clear")
    }
}
