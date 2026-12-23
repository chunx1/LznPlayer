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
        let trash = panel.trashButton
        let originalRemove = panel.onRemove, originalTrash = panel.onTrash
        var removed: [Int] = [], trashed: [URL] = []
        panel.onRemove = { removed.append($0) }
        panel.onTrash = { trashed.append($0!.file) }
        defer { panel.onRemove = originalRemove; panel.onTrash = originalTrash }
        func rightClick(_ view: NSView, in rect: NSRect) -> NSEvent {
            let point = view.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            return NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: player.window.windowNumber, context: nil,
                                      eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func switchMode() { trash.rightMouseDown(with: rightClick(trash, in: trash.bounds)) }
        // The accessory-bar bezel can ignore contentTintColor. Check the actual glyph.
        func drawsRed() -> Bool {
            let image = trash.bitmapImageRepForCachingDisplay(in: trash.bounds)!
            trash.cacheDisplay(in: trash.bounds, to: image)
            for y in 0..<image.pixelsHigh {
                for x in 0..<image.pixelsWide {
                    if let pixel = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                       pixel.alphaComponent > 0.4, pixel.redComponent > 0.65,
                       pixel.greenComponent < 0.5, pixel.blueComponent < 0.5 { return true }
                }
            }
            return false
        }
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
        // A row menu acts on the clicked file even if another row is selected and playing.
        let menu = table.menu(for: rightClick(table, in: table.rect(ofRow: 1)))!
        let removeIndex = menu.indexOfItem(withTitle: "从列表移除")
        precondition(removeIndex >= 0 && menu.indexOfItem(withTitle: "将源文件移到废纸篓") == removeIndex + 1)
        let captured = menu.item(at: removeIndex + 1)?.representedObject as? PlaylistTrashRequest
        precondition(captured != nil && captured == PlaylistTrashRequest(second))
        menu.performActionForItem(at: removeIndex + 1)
        precondition(trashed == [second] && removed.isEmpty)
        click(1)
        precondition(table.selectedRow == 1 && player.paused && player.library.current == first)
        precondition(abs(engine.getDouble("time-pos") - 4) < 0.04)
        precondition(!trash.isHidden && trash.contentTintColor != .systemRed)
        trash.performClick(nil)
        let popup = panel.trashPopup
        precondition(popup.isHidden && popup.toggle.state == .off)
        popup.hover(anchor: true, inside: true)
        wait("Trash switch did not appear on hover") { !popup.isHidden }
        let button = player.window.convertToScreen(trash.convert(trash.bounds, to: nil))
        let host = popup.window!
        precondition(host !== player.window && !host.isVisible && !player.window.isVisible)
        precondition(abs(host.frame.midX - button.midX) <= 1)
        precondition(abs(host.frame.minY - button.maxY) <= 1 || abs(host.frame.maxY - button.minY) <= 1)
        popup.hover(anchor: true, inside: false)
        popup.hover(anchor: false, inside: true)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.22))
        precondition(!popup.isHidden && !popup.drawsBlueTrack)
        popup.toggle.performClick(nil)
        precondition(trash.trashesSource && popup.toggle.state == .on)
        precondition(popup.drawsBlueTrack)
        precondition(trash.contentTintColor == .systemRed && drawsRed() && removed == [1] && trashed == [second])
        popup.hover(anchor: false, inside: false)
        wait("Trash switch did not dismiss") { popup.isHidden }
        trash.performClick(nil)
        let doubleClick = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: player.window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!
        trash.mouseDown(with: doubleClick)
        switchMode()
        precondition(popup.toggle.state == .off)
        precondition(trash.contentTintColor != .systemRed && !drawsRed() && removed == [1] && trashed == [second, second])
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
        // The playing file and the old selection are both hidden by the filter.
        trash.performClick(nil)
        precondition(removed == [1] && trashed == [second, second])
        click(0)
        precondition(player.active == first && player.paused)
        trash.performClick(nil)
        switchMode()
        trash.performClick(nil)
        precondition(removed == [1, 1] && trashed == [second, second, second])
        click(0, count: 2)
        wait("Double click should play the filtered file") {
            player.loaded && player.active == second && !player.paused && engine.getString("pause") == "no"
        }
        panel.endSearch()
        precondition(table.selectedRow == 1 && player.library.current == second)
        popup.present()
        precondition(!popup.isHidden && popup.toggle.state == .on)
        precondition(popup.drawsBlueTrack)
        panel.showMarkers(true)
        precondition(trash.isHidden && popup.isHidden && popup.toggle.state == .off)
        panel.showMarkers(false)
        precondition(!trash.isHidden && trash.contentTintColor != .systemRed)
        print("Playlist clicks passed: select, double click, resume, filter, preview drag, rail seek and trash routing")
    }
}
