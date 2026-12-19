import AppKit
import QuartzCore

extension DropIntegration {
    @MainActor static func checkPlaybackIndicator(_ player: PlayerController, _ media: URL) {
        func checkRate(_ range: CAFrameRateRange, displayHz: Int) {
            let maximum = Float(displayHz > 0 ? displayHz : 60)
            precondition(range.minimum == min(60, maximum) && range.maximum == maximum &&
                         range.preferred == maximum, "Unexpected indicator frame rate for \(displayHz) Hz")
        }
        for hz in [-1, 0, 50, 60, 90, 120, 144, 240] {
            checkRate(PlaybackIndicator.frameRateRange(maximumFramesPerSecond: hz), displayHz: hz)
        }

        let ui = player.ui, engine = player.engine, indicator = ui.playbackIndicator
        precondition(!player.window.isVisible && indicator.isHidden)
        player.open([media])
        wait("Playback indicator fixture did not load") {
            player.loaded && player.active == media && player.duration > 0
        }
        player.pause(true)
        player.seek(to: 2)
        wait("Could not prepare a paused frame") {
            indicator.isHidden && engine.getString("seeking") == "no" && abs(engine.getDouble("time-pos") - 2) < 0.03
        }
        let hadSidebar = !ui.sidebar.isHidden
        if hadSidebar { player.togglePlaylist() }

        func check(_ paused: Bool) {
            ui.layoutSubtreeIfNeeded()
            precondition(player.paused == paused && engine.getString("pause") == (paused ? "yes" : "no"))
            precondition(!indicator.isHidden && indicator.paused == paused)
            let rect = indicator.convert(indicator.bounds, to: ui)
            precondition(!rect.isEmpty && ui.videoBounds.contains(rect))
            precondition(abs(rect.midX - ui.videoBounds.midX) <= 1 && abs(rect.midY - ui.videoBounds.midY) <= 1)
            let center = NSPoint(x: indicator.frame.midX, y: indicator.frame.midY)
            precondition(indicator.hitTest(center) == nil, "The indicator intercepted a click on the video")

            // Inspect the copies installed on the badge, including after a rapid replacement.
            // Reduce Motion may omit the scale animation, but the fade must remain.
            let layers = indicator.layer?.sublayers?.compactMap { $0 as? CAShapeLayer } ?? []
            guard let group = layers.compactMap({ $0.animation(forKey: "playback") as? CAAnimationGroup }).first,
                  let animations = group.animations, !animations.isEmpty else {
                preconditionFailure("Missing playback indicator animation")
            }
            let hz = (indicator.window?.screen ?? NSScreen.main)?.maximumFramesPerSecond ?? 60
            checkRate(group.preferredFrameRateRange, displayHz: hz)
            for animation in animations { checkRate(animation.preferredFrameRateRange, displayHz: hz) }
        }

        // Observe view state, not intermediate animation frames in an offscreen window.
        player.perform(.playPause)
        check(false)
        wait("Play indicator did not disappear") { indicator.isHidden }
        player.scrub(0.25, false)
        precondition(player.paused && indicator.isHidden)
        player.scrub(0.30, true)
        precondition(!player.paused && indicator.isHidden)
        wait("Playback did not resume after scrubbing") {
            engine.getString("seeking") == "no" && engine.getDouble("time-pos") >= 6
        }
        precondition(indicator.isHidden)

        player.togglePlaylist()
        precondition(!ui.sidebar.isHidden && ui.sidebarWidth > 0)
        let originalSize = ui.frame.size
        player.bar.play.performClick(nil)
        check(true)
        for size in [NSSize(width: 1280, height: 720), NSSize(width: 480, height: 270)] {
            ui.setFrameSize(NSSize(width: size.width + ui.sidebarWidth, height: size.height))
            check(true)
        }
        ui.setFrameSize(originalSize)
        for paused in [false, true, false, true] {
            player.togglePlay()
            check(paused)
        }
        wait("Rapid toggles left a stale indicator") { indicator.isHidden }
        precondition(player.paused)
        if !hadSidebar { player.togglePlaylist() }
        player.togglePlay()
        check(false)
        player.stop()
        precondition(indicator.isHidden && player.active == nil && !player.window.isVisible)
        print("Playback indicator passed: frame rate ranges, toggle, button, rapid changes, centering, hit testing, scrub and stop")
    }
}
