import AppKit

/// Feed raw AppKit deltas directly to the hidden player's event handler.
private final class ScrollSample: NSEvent {
    var delta = NSPoint.zero
    var inverted = false
    var precise = true
    override var type: NSEvent.EventType { .scrollWheel }
    override var phase: NSEvent.Phase { .began }
    override var momentumPhase: NSEvent.Phase { [] }
    override var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }
    override var scrollingDeltaX: CGFloat { delta.x }
    override var scrollingDeltaY: CGFloat { delta.y }
    override var hasPreciseScrollingDeltas: Bool { precise }
    override var isDirectionInvertedFromDevice: Bool { inverted }
}

extension DropIntegration {
    @MainActor private static func checkScrollDirections(_ player: PlayerController) {
        let event = ScrollSample()
        let volume = player.volume, start = player.time
        player.defaults.register(defaults: ["volumeStep": 5.0, "seekStep": 5])
        defer { player.defaults.removeObject(forKey: "naturalWheel") }
        func scroll(x: CGFloat = 0, y: CGFloat = 0) {
            event.delta = NSPoint(x: x, y: y)
            player.ui.scrollWheel(with: event)
        }
        for inverted in [false, true] {
            event.inverted = inverted
            // With natural scrolling on, AppKit reports up and left as negative.
            let up: CGFloat = inverted ? -10 : 10
            let left: CGFloat = inverted ? -24 : 24
            for followWheel in [false, true] {
                player.defaults.set(followWheel, forKey: "naturalWheel")
                event.precise = true
                scroll(y: up)
                precondition(player.volume == volume + 2 && player.time == start)
                scroll(y: -up)
                precondition(player.volume == volume)
                scroll(x: left)
                precondition(player.time == start - 1 && player.volume == volume)
                scroll(x: -left)
                precondition(player.time == start)

                event.precise = false
                let sign: Double = inverted && followWheel ? -1 : 1
                scroll(y: up)
                precondition(player.volume == volume + sign * 5)
                scroll(y: -up)
                scroll(x: left)
                precondition(player.time == start - sign * 5)
                scroll(x: -left)
                precondition(player.time == start && player.volume == volume && player.paused)
            }
        }
        print("Scroll directions passed: up/down volume, left/right seek, natural scrolling and wheel preference")
    }

    /// Exercise the real slider callbacks and mpv in the hidden test window.
    @MainActor static func checkTimelineGestures(_ player: PlayerController, _ media: URL) {
        let slider = player.bar.seek, preview = player.ui.preview, engine = player.engine
        func mouse(_ type: NSEvent.EventType, _ fraction: Double, shift: Bool = false, outside: Bool = false) -> NSEvent {
            let point = NSPoint(x: 5 + fraction * (slider.bounds.width - 10),
                                y: outside ? slider.bounds.maxY + 12 : slider.bounds.midY)
            return NSEvent.mouseEvent(with: type, location: slider.convert(point, to: nil),
                                      modifierFlags: shift ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: player.window.windowNumber, context: nil, eventNumber: 0,
                                      clickCount: 1, pressure: 1)!
        }
        func displays(_ view: NSView, _ time: String) -> Bool {
            if view.isHidden { return false }
            if let text = view as? NSTextField { return text.stringValue.contains(time) }
            return view.subviews.contains { displays($0, time) }
        }
        func settled(_ seconds: Double) {
            wait("The main frame did not settle at the preview time") {
                player.settleTimer == nil && engine.getString("seeking") == "no"
                    && abs(engine.getDouble("time-pos") - seconds) < 0.01
            }
            precondition(player.bar.elapsed.stringValue == clockText(seconds))
        }

        player.open([media])
        wait("Long timeline fixture failed to load") {
            player.loaded && player.active == media && abs(player.duration - 240) < 0.001
        }
        player.pause(true)
        player.seek(to: 42)
        settled(42)
        checkScrollDirections(player)
        settled(42)
        player.ui.layoutSubtreeIfNeeded()
        precondition(slider.mediaFPS == 60)

        slider.mouseEntered(with: mouse(.mouseMoved, 0.5))
        slider.modifiersChanged(.shift)
        slider.mouseMoved(with: mouse(.mouseMoved, 0.75, shift: true))
        precondition(displays(preview, "02:30") && !slider.dragging && player.time == 42)
        let anchor = slider.convert(NSPoint(x: 5 + 0.75 * (slider.bounds.width - 10), y: 0), to: player.ui)
        precondition(abs(preview.frame.midX - anchor.x) < 0.01 && preview.frame.minY == player.bar.frame.maxY + 6)
        slider.modifiersChanged([])
        precondition(displays(preview, "03:00") && player.time == 42)

        slider.mouseDown(with: mouse(.leftMouseDown, 0.5))
        slider.modifiersChanged(.shift)
        slider.mouseDragged(with: mouse(.leftMouseDragged, 0.75, shift: true))
        settled(150)
        precondition(displays(preview, "02:30") && slider.pointerFraction == 0.75)
        slider.modifiersChanged([]) // No movement or mouse-up until the new frame is ready.
        settled(180)
        precondition(slider.dragging && displays(preview, "03:00") && slider.fraction == 0.75)
        slider.mouseUp(with: mouse(.leftMouseUp, 0.75, outside: true))
        precondition(!slider.dragging && slider.pointerFraction == nil && preview.isHidden && player.paused)

        slider.mouseDown(with: mouse(.leftMouseDown, 1))
        slider.mouseUp(with: mouse(.leftMouseUp, 1))
        settled(240 - 1.0 / 60)
        player.time = engine.getDouble("time-pos")
        player.updateTime()
        precondition(slider.pointerFraction == 1 && slider.fraction == 1)
        precondition(displays(preview, "03:59") && player.bar.elapsed.stringValue == "03:59")
        precondition(player.bar.total.stringValue == "04:00")
        slider.mouseExited(with: mouse(.mouseMoved, 1, outside: true))
        precondition(preview.isHidden && slider.pointerFraction == nil)
        player.stop()
        print("Timeline gestures passed: hover, Shift drag, modifier release, exit and the last frame")
    }
}
