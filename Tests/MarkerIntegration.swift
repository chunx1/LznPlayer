import AppKit

extension DropIntegration {
    @MainActor static func checkClipMarkers(_ player: PlayerController, _ first: URL, _ other: URL) {
        let side = player.ui.playlist, marker = player.bar.marker, panel = side.markers
        let parent = first.deletingLastPathComponent()
        let output = MarkerOutput.folder(for: first)
        let custom = parent.appendingPathComponent("自选目录", isDirectory: true)
        let original = try! Data(contentsOf: first)
        try! FileManager.default.createDirectory(at: custom, withIntermediateDirectories: false)
        var reply: URL? = nil
        var dialogs = 0
        player.chooseMarkerFolder = { directory, message, _, completion in
            precondition(message.contains("MP4"))
            precondition(directory.resolvingSymlinksInPath().path == output.resolvingSymlinksInPath().path)
            dialogs += 1
            completion(reply)
        }
        func go(_ t: Double) {
            player.seek(to: t)
            wait("Marker position") { abs(player.engine.getDouble("time-pos") - t) < 0.03 }
        }
        func press(_ button: NSButton) {
            precondition(button.isEnabled && !button.isHiddenOrHasHiddenAncestor)
            precondition(NSApp.sendAction(button.action!, to: button.target, from: button))
        }
        let toggle = player.bar.markerSwitch
        let seek = player.bar.seek
        func setSwitch(_ enabled: Bool) {
            let before = player.markerStore.timeline
            let popup = player.bar.markerPopup
            player.ui.layoutSubtreeIfNeeded()
            popup.hover(anchor: true, inside: true)
            wait("Hover on either bookmark state") { !popup.isHidden }
            precondition(toggle.isEnabled && (toggle.state == .on) != enabled)
            toggle.performClick(nil)
            precondition(!popup.isHidden && (toggle.state == .on) == enabled)
            precondition(popup.drawsBlueTrack == enabled)
            popup.dismiss()
            precondition(player.markingEnabled == enabled && panel.markingEnabled == enabled)
            precondition(player.markerStore.timeline == before && marker.isEnabled == enabled)
            precondition(player.menu(.video).item(withTitle: "启用片段标记")?.state == toggle.state)
            if !enabled {
                precondition(seek.markers.isEmpty && seek.markedRanges.isEmpty)
                precondition(marker.menu == nil && panel.dots.allSatisfy { $0.isHidden })
                player.perform(.markClip)
                panel.onAdd?()
                precondition(player.markerStore.timeline == before)
            }
        }
        player.open([first, other])
        wait("Marker fixture") { player.loaded && player.active == first && marker.isEnabled }
        player.pause(true)
        if !player.ui.sidebar.isHidden { player.togglePlaylist() }
        precondition(toggle.state == .on && player.markingEnabled)
        go(2)
        press(marker)
        precondition(player.ui.toastText.stringValue.contains("标记起点") && player.ui.sidebar.isHidden)
        precondition(player.markerStore.timeline.pending != nil && player.bar.seek.markers.count == 1)
        go(3)
        setSwitch(false)
        precondition(player.ui.sidebar.isHidden && player.paused)
        precondition(player.menu(.video).item(withTitle: "标记结束")?.isEnabled == false)
        let restart = PlayerController()
        restart.connectMarkers()
        precondition(!restart.markingEnabled && restart.bar.markerSwitch.state == .off)
        let videoMenu = player.menu(.video)
        let item = videoMenu.item(withTitle: "启用片段标记")!
        precondition(NSApp.sendAction(item.action!, to: item.target, from: item))
        precondition(toggle.state == .on && marker.isEnabled && seek.markers.count == 1)
        precondition(marker.contentTintColor == player.bar.markerColor.color)
        go(1)
        player.perform(.markClip)
        precondition(player.markerStore.timeline.pending != nil && player.ui.sidebar.isHidden)
        let blue = marker.menu!.item(withTitle: "蓝色")!
        precondition(NSApp.sendAction(blue.action!, to: blue.target, from: blue))
        go(4)
        press(marker)
        player.ui.layoutSubtreeIfNeeded()
        precondition(!player.ui.sidebar.isHidden && side.showingMarkers && !panel.isHidden)
        precondition(player.ui.toastText.stringValue.contains("标记结束") && player.paused)
        precondition(!FileManager.default.fileExists(atPath: output.path) && dialogs == 0)
        precondition(player.bar.seek.markedRanges.count == 1 && player.bar.seek.markers.count == 2)
        precondition(panel.table.selectedRow == 0 && panel.table.numberOfRows == 1)
        let clip = player.markerStore.timeline.points[0]
        precondition(clip.color == .blue && abs(clip.length! - 2) < 0.05)
        press(side.listTab)
        precondition(!side.showingMarkers && panel.isHidden && player.active == first)
        press(side.markerTab)
        precondition(side.showingMarkers && panel.table.selectedRow == 0)
        seek.range = (0.2, 0.6)
        setSwitch(false)
        precondition(seek.range.0 == 0.2 && seek.range.1 == 0.6 && player.paused)
        seek.range = (nil, nil)
        precondition(panel.count == 1 && panel.table.selectedRow == 0 && panel.export.isEnabled)
        panel.onSeek?(clip.time)
        wait("Markers stay navigable when disabled") { abs(player.engine.getDouble("time-pos") - clip.time) < 0.03 }
        press(panel.export)
        precondition(dialogs == 1 && player.markerExport == nil)
        reply = output
        press(panel.export)
        wait("Default marker export") { player.markerExport == nil }
        func exported(_ folder: URL) -> [URL] {
            try! FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "mp4" && !$0.lastPathComponent.hasPrefix(".") }
        }
        let result = exported(output)
        precondition(dialogs == 2 && result.count == 1, player.ui.toastText.stringValue)
        let tags = try! result[0].resourceValues(forKeys: [.labelNumberKey, .tagNamesKey])
        precondition(tags.labelNumber == MarkerColor.blue.labelNumber && tags.tagNames?.count == 1)
        press(panel.export)
        wait("Export same candidate twice") { player.markerExport == nil }
        precondition(exported(output).count == 2)
        setSwitch(true)
        precondition(seek.markers.count == 2 && seek.markedRanges.count == 1 && seek.markers[0].color == .blue)
        go(7)
        press(marker)
        go(8)
        press(marker)
        precondition(panel.table.numberOfRows == 2 && panel.table.selectedRow == 1)
        reply = custom
        press(panel.all)
        wait("Batch marker export") { player.markerExport == nil }
        precondition(exported(custom).count == 2 && dialogs == 4)
        precondition(try! Data(contentsOf: first) == original)
        panel.applyFilter(.blue)
        precondition(panel.table.numberOfRows == 1)
        panel.applyFilter(nil)
        // On a tab switch the table can be laid out only after the focus change.
        press(side.listTab)
        var many = MarkerTimeline(duration: 20)
        for n in 0..<18 {
            try! many.mark(at: Double(n), color: .green)
            try! many.mark(at: Double(n) + 0.5, color: .green)
        }
        panel.update(file: first, timeline: many, color: .green, temporary: false, focus: many.points.last!.id)
        player.showSidebar(markers: true)
        player.ui.layoutSubtreeIfNeeded()
        wait("Reveal last clip when switching to markers") {
            let row = panel.table.selectedRow
            guard row == 17 else { return false }
            let rect = panel.table.rect(ofRow: row)
            return panel.table.enclosingScrollView!.documentVisibleRect.contains(NSPoint(x: rect.midX, y: rect.midY))
        }
        setSwitch(false)
        player.playIndex(1)
        wait("Marker separation") { player.loaded && player.active == other }
        player.pause(true)
        precondition(panel.count == 0 && player.bar.seek.markers.isEmpty)
        player.playIndex(0)
        wait("Marker restore") { player.loaded && player.active == first }
        player.pause(true)
        precondition(panel.count == 2 && toggle.state == .off && seek.markers.isEmpty && seek.markedRanges.isEmpty)
        setSwitch(true)
        precondition(seek.markers.count == 4 && seek.markedRanges.count == 2)
        player.perform(.markClip)
        player.cancelMarkerStart()
        precondition(player.markerStore.timeline.pending == nil && panel.count == 2)
        player.stop()
        print("Marker switch passed: saved state, menu, shortcut guard, pending start, A–B, hidden export, file changes and restore")
        print("Markers passed: two clicks, validation, color, automatic sidebar, both tabs, destination, cancellation, files, no overwrite, batch and restore")
    }
}
