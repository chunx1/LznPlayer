import AppKit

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
            let controls: [NSView] = [bar.open, bar.speaker, bar.volume, bar.autoNext, bar.previous, bar.play, bar.next, bar.repeatButton,
                                      bar.speed, bar.captions, bar.list, bar.fullscreen, bar.seek]
            for control in controls where !control.isHiddenOrHasHiddenAncestor {
                let found = hit(center(control))
                precondition(found === control || found.isDescendant(of: control),
                             "Lost \(control) at \(center(control)) to \(found), bar \(bar.frame), toast \(ui.toast.frame)")
            }
        }
        func drag(_ point: NSPoint, dx: CGFloat, dy: CGFloat) {
            let target = hit(point)
            precondition(target !== ui && !(target is NSButton) && !(target is TransportSlider))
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
        func reset(_ point: NSPoint) {
            let target = hit(point)
            precondition(target !== ui && !(target is NSButton) && !(target is TransportSlider))
            for count in 1...2 {
                target.mouseDown(with: mouse(.leftMouseDown, point, clicks: count))
                target.mouseUp(with: mouse(.leftMouseUp, point, clicks: count))
            }
            ui.layoutSubtreeIfNeeded()
            checkPlacement()
            precondition(abs(bar.frame.midX - start.midX) <= 1 && abs(bar.frame.minY - start.minY) <= 1)
        }

        precondition(bar.autoNext.image != nil && bar.repeatButton.image != nil)
        for width: CGFloat in [300, 367, 368, 433, 434, 480, 533, 534, 573, 574, 603, 604, 688, 1280] {
            resize(width, 720)
            checkPlacement()
            let visible = bar.pane.body.subviews.filter { !$0.isHidden && ($0 is NSButton || $0 is TransportSlider) }
            precondition(!bar.autoNext.isHidden && !bar.repeatButton.isHidden)
            for (index, item) in visible.enumerated() {
                precondition(bar.bounds.contains(item.frame))
                precondition(!visible.dropFirst(index + 1).contains { item.frame.intersects($0.frame) },
                             "Overlapping playback controls at width \(width): \(item.frame)")
            }
        }
        // Probe lower glass, elapsed time and total duration separately.
        drag(NSPoint(x: start.midX, y: start.minY + 4), dx: 116, dy: 150)
        precondition(abs(bar.frame.midX - start.midX - 116) <= 1 && abs(bar.frame.minY - start.minY - 150) <= 1)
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
        precondition(ui.preview.frame.height > 26 && ui.preview.frame.maxY <= bar.frame.minY)
        ui.hover(nil, duration: player.duration)

        resize(480, 270)
        player.toggleInfo()
        ui.show("播放速度  1.5×")
        ui.layoutSubtreeIfNeeded()
        checkPlacement()
        precondition(bar.frame.width < start.width)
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
        ui.moveControls(to: nil)
        precondition(bar.frame == start)
        print("Control bar passed: drag, reset, controls, overlays, lower preview, session position and fresh launch layout")
    }
}
