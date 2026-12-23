import AppKit

extension HoverSwitchPopup {
    // The native thumb can move even if the track stays gray in a child panel.
    var drawsBlueTrack: Bool {
        let image = bitmapImageRepForCachingDisplay(in: toggle.frame)!
        cacheDisplay(in: toggle.frame, to: image)
        var blue = 0
        for y in 0..<image.pixelsHigh {
            for x in 0..<image.pixelsWide {
                if let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                   color.alphaComponent > 0.5, color.blueComponent > 0.65,
                   color.blueComponent - color.redComponent > 0.35 { blue += 1 }
            }
        }
        return blue > image.pixelsWide * image.pixelsHigh / 10
    }
}

extension DropIntegration {
    @MainActor static func checkControlBar(_ player: PlayerController, _ media: URL, _ other: URL) {
        let ui = player.ui, bar = player.bar, engine = player.engine
        let window = player.window!
        player.open([media])
        wait("Control bar fixture did not load") { player.loaded && player.active == media && player.duration > 0 }
        player.pause(true)
        player.seek(to: 7)
        wait("Could not pause at a known frame") {
            engine.getString("seeking") == "no" && abs(engine.getDouble("time-pos") - 7) < 0.03
        }
        let openSidebar = ui.sidebar.isHidden
        if openSidebar { player.togglePlaylist() }
        let originalSize = ui.frame.size
        defer {
            player.stop()
            ui.setFrameSize(originalSize)
            if openSidebar { player.togglePlaylist() }
        }
        func resize(_ videoWidth: CGFloat, _ height: CGFloat) {
            ui.setFrameSize(NSSize(width: videoWidth + ui.sidebarWidth, height: height))
            ui.showTabs(true)
            ui.layoutSubtreeIfNeeded()
        }
        resize(1280, 720)
        let start = bar.frame, windowFrame = window.frame
        precondition(abs(start.midX - ui.videoBounds.midX) <= 1 && start.minY < 40)

        func hit(_ point: NSPoint) -> NSView {
            guard let target = ui.hitTest(ui.convert(point, to: ui.superview)) else {
                preconditionFailure("Control bar did not receive the pointer at \(point)")
            }
            return target
        }
        func center(_ view: NSView) -> NSPoint {
            view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: ui)
        }
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint, clicks: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: ui.convert(point, to: nil), modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        }
        func checkPlacement() {
            precondition(ui.videoBounds.contains(bar.frame) && bar.frame.maxY <= ui.videoBounds.maxY - 40)
            precondition(bar.frame.maxX <= ui.sidebar.frame.minX && bar.frame.maxY <= ui.tabBar.frame.minY)
            precondition(player.paused && engine.getString("pause") == "yes" && player.active == media)
            precondition(abs(engine.getDouble("time-pos") - 7) < 0.03 && window.frame == windowFrame)
            let controls: [NSView] = [bar.open, bar.speaker, bar.volume, bar.rotate, bar.autoNext, bar.previous, bar.play, bar.next, bar.repeatButton,
                                      bar.marker, bar.speed, bar.captions, bar.list, bar.fullscreen, bar.seek]
            for control in controls where !control.isHiddenOrHasHiddenAncestor {
                let found = hit(center(control))
                precondition(found === control || found.isDescendant(of: control),
                             "Lost \(control) at \(center(control)) to \(found), bar \(bar.frame), toast \(ui.toast.frame)")
            }
        }
        func drag(_ point: NSPoint, dx: CGFloat, dy: CGFloat) {
            let target = hit(point)
            precondition(target !== ui && !(target is NSButton) && !(target is NSSwitch) && !(target is TransportSlider))
            target.mouseDown(with: mouse(.leftMouseDown, point))
            // Send the whole sequence to the original receiver, even outside the window.
            for part: CGFloat in [0.5, 1] {
                let next = NSPoint(x: point.x + dx * part, y: point.y + dy * part)
                target.mouseDragged(with: mouse(.leftMouseDragged, next))
                ui.layoutSubtreeIfNeeded()
                checkPlacement()
            }
            target.mouseUp(with: mouse(.leftMouseUp, NSPoint(x: point.x + dx, y: point.y + dy)))
            ui.layoutSubtreeIfNeeded()
            checkPlacement()
        }
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        func doubleClick(_ point: NSPoint) {
            let target = hit(point)
            precondition(target !== ui && !(target is NSButton) && !(target is NSSwitch) && !(target is TransportSlider))
            for count in 1...2 {
                target.mouseDown(with: mouse(.leftMouseDown, point, clicks: count))
                target.mouseUp(with: mouse(.leftMouseUp, point, clicks: count))
            }
        }
        func reset(_ point: NSPoint) {
            let before = bar.frame
            doubleClick(point)
            if !reduced {
                precondition(bar.frame == before && bar.isRepositioning)
                wait("Double-click should move through intermediate positions") { bar.frame != before }
                precondition(bar.frame != start)
                checkPlacement()
            }
            wait("Control bar did not settle at home") { ui.controlPosition == nil && !bar.isRepositioning }
            ui.layoutSubtreeIfNeeded()
            checkPlacement()
            precondition(abs(bar.frame.midX - start.midX) <= 1 && abs(bar.frame.minY - start.minY) <= 1)
        }

        precondition(bar.autoNext.image != nil && bar.repeatButton.image != nil && bar.marker.image != nil)
        precondition(bar.rotate.image != nil && bar.rotate.isEnabled && bar.rotate.run != nil)
        precondition(bar.rotate.toolTip?.contains("顺时针旋转 90°") == true)
        precondition(bar.rotate.accessibilityLabel() == bar.rotate.toolTip)
        precondition(bar.marker.toolTip?.contains("标记") == true)
        precondition(bar.marker.contentTintColor == bar.markerColor.color)
        for width: CGFloat in [300, 367, 368, 433, 434, 439, 440, 467, 468, 480, 493, 494, 533, 534, 551, 552, 573, 574, 593, 594, 603, 604, 688, 728, 1280] {
            resize(width, 720)
            checkPlacement()
            let visible = bar.pane.body.subviews.filter { !$0.isHidden && ($0 is NSButton || $0 is TransportSlider) }
            precondition(!bar.autoNext.isHidden && !bar.repeatButton.isHidden && !bar.marker.isHidden)
            precondition(!bar.rotate.isHidden && bar.rotate.frame.maxX <= bar.autoNext.frame.minX)
            if bar.volume.isHidden {
                precondition(bar.speaker.frame.maxX <= bar.rotate.frame.minX)
            } else {
                precondition(bar.volume.frame.width >= 32 && bar.volume.frame.maxX <= bar.rotate.frame.minX)
            }
            precondition(bar.repeatButton.frame.maxX <= bar.marker.frame.minX)
            precondition(bar.marker.frame.maxX <= bar.list.frame.minX)
            if !bar.speed.isHidden { precondition(bar.marker.frame.maxX <= bar.speed.frame.minX) }
            let popup = bar.markerPopup
            precondition(popup.isHidden)
            popup.present()
            let toggle = bar.markerSwitch
            let found = hit(center(toggle))
            precondition(!popup.isHidden && toggle.isEnabled && (found === toggle || found.isDescendant(of: toggle)))
            precondition(ui.videoBounds.contains(popup.frame))
            precondition(abs(popup.frame.midX - center(bar.marker).x) < 0.5)
            precondition(abs(center(toggle).x - center(bar.marker).x) < 0.5)
            let bookmark = bar.marker.convert(bar.marker.bounds, to: ui)
            let upperEdge = NSPoint(x: bookmark.midX, y: bookmark.maxY - 1)
            precondition(abs(popup.frame.minY - bookmark.midY - 12) < 0.5)
            precondition(hit(upperEdge) === bar.marker)
            let rail = bar.seek.convert(bar.seek.bounds, to: ui)
            let covered = rail.intersection(popup.frame)
            if !covered.isEmpty {
                let point = NSPoint(x: covered.midX, y: rail.midY)
                let target = hit(point)
                precondition(target === popup || target.isDescendant(of: popup))
            }
            popup.dismiss()
            if !covered.isEmpty {
                precondition(hit(NSPoint(x: covered.midX, y: rail.midY)) === bar.seek)
            }
            for (index, item) in visible.enumerated() {
                precondition(bar.bounds.contains(item.frame))
                precondition(!visible.dropFirst(index + 1).contains { item.frame.intersects($0.frame) },
                             "Overlapping playback controls at width \(width): \(item.frame)")
            }
        }
        let popup = bar.markerPopup
        popup.hover(anchor: true, inside: true)
        popup.hover(anchor: true, inside: false)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.21))
        precondition(popup.isHidden)
        popup.hover(anchor: true, inside: true)
        wait("Bookmark hover") { !popup.isHidden }
        popup.hover(anchor: true, inside: false)
        popup.hover(anchor: false, inside: true)
        let railPoint = NSPoint(x: popup.frame.midX, y: center(bar.seek).y)
        let switchHit = hit(railPoint)
        precondition(switchHit === bar.markerSwitch || switchHit.isDescendant(of: bar.markerSwitch))
        bar.seek.mouseEntered(with: mouse(.mouseMoved, railPoint))
        bar.seek.mouseMoved(with: mouse(.mouseMoved, railPoint))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.23))
        precondition(!popup.isHidden && ui.preview.isHidden && bar.seek.pointerFraction == nil)
        popup.hover(anchor: false, inside: false)
        wait("Dismiss marker switch after exiting") { popup.isHidden }
        precondition(hit(railPoint) === bar.seek)
        popup.present()
        bar.seek.mouseMoved(with: mouse(.mouseMoved, center(bar.seek)))
        precondition(popup.isHidden && !ui.preview.isHidden)
        bar.seek.mouseExited(with: mouse(.mouseMoved, center(bar.seek)))
        popup.present()
        ui.displayControls(false)
        precondition(popup.isHidden)
        player.reveal()
        ui.layoutSubtreeIfNeeded()
        checkPlacement()
        // Probe lower glass, elapsed time and total duration separately.
        drag(NSPoint(x: start.midX, y: start.minY + 4), dx: 116, dy: 150)
        precondition(abs(bar.frame.midX - start.midX - 116) <= 1 && abs(bar.frame.minY - start.minY - 150) <= 1)
        if !reduced {
            let before = bar.frame
            doubleClick(NSPoint(x: before.midX, y: before.minY + 5))
            wait("Grip should initiate a smooth return") { bar.frame.minY < before.minY - 10 }
            let midReturn = bar.frame
            precondition(bar.isRepositioning && midReturn.minY > start.minY)
            ui.hover(0.5, duration: player.duration, file: media, width: 200)
            bar.markerPopup.present()
            precondition(ui.preview.isHidden && bar.markerPopup.isHidden)
            drag(NSPoint(x: midReturn.midX, y: midReturn.minY + 5), dx: -60, dy: 35)
            let grabbed = bar.frame
            precondition(abs(grabbed.midX - midReturn.midX + 60) <= 1 && abs(grabbed.minY - midReturn.minY - 35) <= 1)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.46))
            precondition(bar.frame == grabbed && !bar.isRepositioning)
        }
        reset(center(bar.elapsed))
        drag(center(bar.elapsed), dx: -92, dy: 124)
        precondition(bar.frame.midX < start.midX && bar.frame.minY > start.minY)
        reset(NSPoint(x: bar.frame.midX, y: bar.frame.maxY - 3))
        drag(center(bar.total), dx: ui.bounds.width, dy: ui.bounds.height)
        precondition(bar.frame.minY > ui.videoBounds.midY && bar.frame.midX > ui.videoBounds.midX)
        player.placeSubtitles()
        precondition(engine.getDouble("sub-pos") == 100)
        ui.hover(0.5, duration: player.duration, file: media, width: 200)
        ui.layoutSubtreeIfNeeded()
        precondition(!ui.preview.isHidden && ui.videoBounds.contains(ui.preview.frame))
        precondition(ui.preview.frame.height > 26 && ui.preview.frame.minY == bar.frame.maxY + 6)
        ui.hover(nil, duration: player.duration)

        resize(480, 270)
        player.toggleInfo()
        ui.show("播放速度  1.5×")
        ui.layoutSubtreeIfNeeded()
        checkPlacement()
        precondition(bar.frame.width < start.width)
        ui.hover(0.5, duration: player.duration, file: media, width: 360)
        ui.layoutSubtreeIfNeeded()
        precondition(!ui.preview.isHidden && ui.preview.frame.minY == bar.frame.maxY + 6)
        precondition(ui.preview.frame.maxY < ui.tabBar.frame.minY && ui.preview.frame.width < 200)
        ui.hover(nil, duration: player.duration)
        precondition(!bar.frame.intersects(ui.toast.frame) && !bar.frame.intersects(ui.info.frame))
        precondition(!ui.info.frame.isEmpty && !ui.toast.frame.intersects(ui.info.frame))
        player.toggleInfo()
        drag(center(bar.total), dx: -ui.bounds.width, dy: -ui.bounds.height)
        precondition(bar.frame.midY < ui.videoBounds.midY)
        resize(1280, 720)
        checkPlacement()
        reset(center(bar.total))
        player.placeSubtitles()
        precondition(engine.getDouble("sub-pos") < 100)

        drag(center(bar.elapsed), dx: -120, dy: 280)
        let moved = bar.frame
        ui.displayControls(false)
        player.reveal()
        ui.layoutSubtreeIfNeeded()
        precondition(bar.frame == moved && !bar.isHidden)
        player.open([other])
        wait("Could not change video") { player.loaded && player.active == other }
        player.pause(true)
        resize(1280, 720)
        precondition(bar.frame == moved)
        let fresh = PlayerSurface(frame: ui.frame)
        fresh.sidebar.isHidden = false
        fresh.layoutSubtreeIfNeeded()
        precondition(fresh.controls.frame == start)
        let menu = player.menu(.window)
        let restore = menu.item(withTitle: "恢复控制栏默认位置")!
        precondition(restore.isEnabled && NSApp.sendAction(restore.action!, to: restore.target, from: restore))
        if !reduced { precondition(bar.frame == moved && bar.isRepositioning) }
        wait("Window menu reset") { !bar.isRepositioning && ui.controlPosition == nil }
        precondition(bar.frame == start)
        doubleClick(NSPoint(x: start.midX, y: start.minY + 5))
        precondition(bar.frame == start && !bar.isRepositioning)
        print("Control bar passed: drag, smooth grip and menu reset, re-grab, controls, overlays, upper preview and session layout")
    }
}
