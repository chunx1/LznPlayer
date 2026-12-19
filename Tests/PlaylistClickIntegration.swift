import AppKit

extension DropIntegration {
    @MainActor static func checkPlaylistClicks(_ player: PlayerController, _ first: URL, _ second: URL) {
        let ui = player.ui, panel = ui.playlist, engine = player.engine
        let wasHidden = ui.sidebar.isHidden
        if wasHidden { player.togglePlaylist() }
        defer {
            player.stop()
            if wasHidden { player.togglePlaylist() }
        }
        player.open([first, second])
        wait("Playlist fixture failed to load") { player.loaded && player.active == first && player.duration > 0 }
        player.pause(true)
        player.seek(to: 4)
        wait("Could not establish position") { abs(engine.getDouble("time-pos") - 4) < 0.04 }
        let scroll = panel.subviews.compactMap { $0 as? NSScrollView }.first!
        let table = scroll.documentView as! NSTableView
        func click(_ row: Int, count: Int = 1, drag: Bool = false, rail: Bool = false) {
            ui.layoutSubtreeIfNeeded()
            let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true)!
            cell.layoutSubtreeIfNeeded()
            let thumbnail = cell.subviews.compactMap { $0 as? ScrubThumbnail }.first!
            let center = NSPoint(x: thumbnail.bounds.midX, y: rail ? 7 : thumbnail.bounds.midY)
            let point = thumbnail.convert(center, to: nil)
            func mouse(_ type: NSEvent.EventType, offset: CGFloat = 0) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x + offset, y: point.y),
                                   modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: player.window.windowNumber, context: nil, eventNumber: 0,
                                   clickCount: count, pressure: 1)!
            }
            thumbnail.mouseDown(with: mouse(.leftMouseDown))
            if drag { thumbnail.mouseDragged(with: mouse(.leftMouseDragged, offset: 13)) }
            thumbnail.mouseUp(with: mouse(.leftMouseUp))
        }
        click(0)
        click(1, count: 2, drag: true)
        precondition(table.selectedRow == 0 && player.paused && player.active == first)
        click(1)
        precondition(table.selectedRow == 1 && player.paused && player.library.current == first)
        precondition(abs(engine.getDouble("time-pos") - 4) < 0.04)
        click(0, rail: true)
        wait("A single rail click should still seek") { abs(engine.getDouble("time-pos") - 10) < 0.04 }
        click(0)
        click(0, count: 2)
        precondition(player.loaded && !player.paused && player.currentPosition >= 9.9)
        player.pause(true)
        panel.focusSearch()
        let search = panel.subviews.compactMap { $0 as? NSSearchField }.first!
        search.stringValue = second.lastPathComponent
        panel.refresh(player.library)
        precondition(table.numberOfRows == 1)
        click(0)
        precondition(player.active == first && player.paused)
        click(0, count: 2)
        wait("Double click should play the filtered file") {
            player.loaded && player.active == second && !player.paused && engine.getString("pause") == "no"
        }
        panel.endSearch()
        precondition(table.selectedRow == 1 && player.library.current == second)
        print("Playlist clicks passed: select, double click, resume, filter, preview drag and rail seek")
    }
}
