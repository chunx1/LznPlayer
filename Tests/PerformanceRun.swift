import AppKit
import Darwin

/// Local reproducible benchmark. No input injection, player preferences, user media or audio.
@main enum PerformanceRun {
    static func now() -> Double { ProcessInfo.processInfo.systemUptime }
    static func cpu() -> Double {
        var r = rusage()
        getrusage(RUSAGE_SELF, &r)
        return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6
    }
    @MainActor static func pump(_ seconds: Double) {
        autoreleasepool {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
            if NSApp.activationPolicy() == .accessory {
                // This harness runs outside NSApp.run(). Dispatch our own
                // window server notifications, including occlusion changes.
                while let event = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) {
                    NSApp.sendEvent(event)
                }
                NSApp.updateWindows()
            }
        }
    }
    @MainActor static func wait(_ error: String, until done: () -> Bool) {
        let end = now() + 8
        while !done() {
            precondition(now() < end, error)
            pump(0.001)
        }
    }
    @MainActor static func main() {
        precondition(Bundle.main.bundleIdentifier == nil && ProcessInfo.processInfo.processName.hasPrefix("MotPerfTests-"))
        let app = NSApplication.shared
        let visible = ProcessInfo.processInfo.environment["PERF_WINDOW"] == "1"
        _ = app.setActivationPolicy(visible ? .accessory : .prohibited)
        if visible { app.finishLaunching() }
        let defaults = UserDefaults.standard
        defaults.register(defaults: AdvancedMedia.defaults)
        defaults.register(defaults: SubtitleOptions.defaults)
        defaults.register(defaults: ["remember": false, "playlist.persist": false, "siblings": false, "autoNext": false])
        let player = PlayerController()
        let engine = player.engine
        let window = PlayerWindow(contentRect: player.ui.frame, styleMask: .borderless, backing: .buffered, defer: false)
        player.window = window
        window.contentView = player.ui
        AdvancedPanel.register(sections: player.advancedSections(), defaults: defaults)
        player.ui.layoutSubtreeIfNeeded()
        player.connectUI()
        var restarts = 0
        engine.eventHandler = { [weak player] name, message in
            if name == "playback-restart" { restarts += 1 }
            player?.event(name, message)
        }
        player.ready = engine.start()
        precondition(player.ready && engine.setString("ao", value: "null") && engine.setString("mute", value: "yes"))
        precondition(!window.isVisible && !player.library.persistsQueue)
        if visible {
            window.center()
            window.ignoresMouseEvents = true
            window.orderFrontRegardless()
            let deadline = now() + 3
            while !window.occlusionState.contains(.visible) && now() < deadline { pump(0.01) }
            guard window.occlusionState.contains(.visible) else {
                print("Unable to verify window visibility. No measurement taken.")
                engine.shutdown()
                window.orderOut(nil)
                exit(2)
            }
            print("Visible test window, render target", engine.convertToBacking(engine.bounds).size)
        }
        // As in EngineSmoke, return offscreen drawables that WindowServer will
        // never present. Otherwise this setup measures only decoding after ~16 frames.
        let consume = visible ? nil : Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            engine.layer?.sublayers?.first?.contents = nil
            CATransaction.commit()
        }
        func draws() -> Double {
            guard engine.responds(to: NSSelectorFromString("renderedFrameCount")),
                  let count = engine.value(forKey: "renderedFrameCount") as? NSNumber else { return .nan }
            return count.doubleValue
        }
        defer { consume?.invalidate(); engine.eventHandler = nil; engine.shutdown(); window.orderOut(nil) }
        if let crop = ProcessInfo.processInfo.environment["PERF_CROP"] { defaults.set(crop, forKey: "video.crop") }
        player.applyMediaSettings()
        for input in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath: input).standardizedFileURL
            let initial = restarts, start = now()
            player.open([url])
            wait("start") { player.loaded && player.active == url && restarts > initial && player.duration > 2 }
            let startup = now() - start
            let limit = min(5.0, player.duration - 1)
            wait("warm up") { player.number("time-pos") >= 0.35 }
            // First seek-free stretch. Media time is not a measurement of delivered frames.
            let dropped = player.number("frame-drop-count"), decoder = player.number("decoder-frame-drop-count")
            let wall = now(), work = cpu(), initialDraws = draws()
            let t0 = player.number("time-pos")
            var maxGap = 0.0, prior = wall
            while now() - wall < limit {
                pump(0.004)
                if visible && !window.occlusionState.contains(.visible) {
                    print("Window covered during sample, discard this measurement")
                    return
                }
                let current = now()
                maxGap = max(maxGap, current - prior)
                prior = current
            }
            let elapsed = now() - wall
            let pct = (cpu() - work) * 100 / elapsed
            let rate = (draws() - initialDraws) / elapsed
            let speed = (player.number("time-pos") - t0) / elapsed
            let losses = player.number("frame-drop-count") - dropped
            let lossesDec = player.number("decoder-frame-drop-count") - decoder
            let mode = engine.getString("hwdec-current") ?? "unknown"
            player.pause(true)
            var times = [Double]()
            let fps = player.number("container-fps", fallback: 60)
            let duration = player.duration
            for f in [0.75,0.13,0.55,0.26,0.82,0.36,0.52,0.18,0.94,0.27] {
                let pos = duration * f
                let previous = restarts, start = now()
                player.seek(to: pos)
                wait("inexact seek") {
                    restarts > previous && abs(player.number("time-pos") - pos) < 1.1/fps
                }
                times.append(1000 * (now() - start))
            }
            times.sort()
            let during = restarts, workBefore = cpu()
            // 120-Hz pointer samples over a one-second sweep. Test production coalescing and release.
            for n in 0..<120 {
                player.scrub(0.06 + Double(n) / 150.0, false)
                pump(1/120.0)
            }
            let release = now(), after = restarts
            let fraction = 0.865
            player.scrub(fraction, true)
            wait("drag release") {
                restarts > after && abs(player.number("time-pos") - fraction * duration) < 1.1/fps
            }
            let settle = (now() - release) * 1000
            let dragCPU = 1000 * (cpu() - workBefore)
            let drift = abs(player.number("time-pos") - fraction * duration)
            precondition(player.paused && window.isVisible == visible)
            print(url.lastPathComponent, mode, String(format:
                "startup=%.1fms speed=%.3fx cpu=%.1f%% rendered=%.1f gapMax=%.1fms drops=%.0f/%.0f seekMed=%.1fms seekMax=%.1fms dragRestarts=%d release=%.1fms error=%.2fms dragCPU=%.1fms",
                startup*1000, speed, pct, rate, maxGap*1000, losses, lossesDec,
                (times[4]+times[5])/2, times.last!, after-during, settle, drift*1000, dragCPU))
            fflush(stdout)
            player.stop()
            pump(0.1)
        }
    }
}
