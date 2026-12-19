import AppKit

/// Small harness for exercising the production extension without launching the app.
@MainActor final class PlayerController {
    let engine = MotVideoView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
    let defaults: UserDefaults
    let active: URL?
    struct Session { var isPrivateSession = false }
    var library = Session()
    var loaded = false
    var memoryConstrained = false
    var packetBudget: PacketBudget?
    var ui: PlayerController { self }

    init(defaults: UserDefaults, file: URL) {
        self.defaults = defaults
        active = file
    }

    func number(_ key: String) -> Double {
        let value = engine.getDouble(key)
        return value.isFinite ? value : 0
    }

    func show(_ text: String) {
        precondition(text.hasPrefix("字幕延迟") || text.hasPrefix("已载入"), "Unexpected player message: \(text)")
    }
    func placeSubtitles() {}
}

@main enum AdvancedMediaSmoke {
    @MainActor static func wait(_ message: String, _ ready: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: 5)
        while !ready() {
            precondition(deadline.timeIntervalSinceNow > 0, message)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    @MainActor static func main() {
        let suite = "MotPlayer.AdvancedTests.\(UUID().uuidString)"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.register(defaults: AdvancedMedia.defaults)
        preferences.register(defaults: SubtitleOptions.defaults)
        precondition(AdvancedMedia.audioGraph(preferences).isEmpty)
        precondition(AdvancedMedia.videoGraph(preferences).isEmpty)
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        let directory = file.deletingLastPathComponent()
        _ = NSApplication.shared.setActivationPolicy(.accessory)
        let player = PlayerController(defaults: preferences, file: file)
        let engine = player.engine
        let window = NSWindow(contentRect: engine.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView?.addSubview(engine)
        // Offscreen drawables have no WindowServer consumer.
        let consume = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            engine.layer?.sublayers?.first?.contents = nil
            CATransaction.commit()
        }
        defer { consume.invalidate() }
        defer { engine.shutdown() }
        precondition(engine.start())
        precondition(engine.setString("ao", value: "null"))
        precondition(engine.setString("mute", value: "yes"))
        var restarts = 0
        engine.eventHandler = { event, detail in
            switch event {
            case "file-loaded":
                player.loaded = true
                player.mediaFileLoaded()
            case "video-reconfig" where player.loaded: player.applyOutputSettings()
            case "playback-restart": restarts += 1
            case "error": fatalError(detail ?? "Load failed")
            default: break
            }
        }
        func load(_ other: URL? = nil) {
            player.loaded = false
            restarts = 0
            player.prepareMediaFile()
            precondition(engine.setString("pause", value: "yes"))
            precondition(engine.command(["loadfile", (other ?? file).path, "replace"]))
            wait("Missing decoded frame") { player.loaded && restarts > 0 }
        }
        let options: [String: Any] = [
            "video.brightness": 25, "video.contrast": 12, "video.saturation": -20, "video.sharpen": 0.55,
            "video.crop": "1:1", "video.mirror": true, "audio.eq.1": -4.0, "audio.eq.3": 5.0,
            "audio.voice": true, "audio.normalize": true, "audio.delay": 0.2,
            "subtitle.dual": true, "subtitle.language": "zh-Hans", "subtitle.secondLanguage": "en",
            "subtitle.rememberLanguage": true, "subtitle.secondPosition": 7, "performance.cacheMB": 64
        ]
        for (key, value) in options { preferences.set(value, forKey: key) }
        player.applyMediaSettings()
        load()
        precondition(engine.getString("vf")?.contains("hflip") == true)
        precondition(engine.getString("af")?.contains("dynaudnorm") == true)
        wait("Centered output crop was not applied") { player.number("video-out-params/crop-w") == 1080 }
        precondition(player.number("audio-out-params/samplerate") == 48000)
        precondition(player.number("brightness") == 25 && player.number("saturation") == -20)
        precondition(player.number("contrast") == 12 && abs(player.number("sharpen") - 0.55) < 0.001)
        precondition(abs(player.number("audio-delay") - 0.2) < 0.001)
        precondition(engine.getString("hwdec-current") == "videotoolbox-copy")
        precondition(engine.getString("current-ao") == "null")
        precondition(engine.getString("cache") == "yes")
        precondition(player.number("demuxer-max-bytes") == 48 * 1024 * 1024)
        precondition(player.number("secondary-sub-pos") == 7)
        precondition(player.number("track-list/count") == 5)
        wait("Expected simultaneous Chinese and English subtitles") {
            engine.getString("sub-text") == "zh-Hans" && engine.getString("secondary-sub-text") == "en"
        }
        let primary = engine.getString("sid")!
        let second = engine.getString("secondary-sid")!
        func checkTiming(_ offset: Double, prefix: String) {
            player.adjustSubtitle(offset)
            precondition(engine.getDouble("sub-delay") == offset && engine.getDouble("secondary-sub-delay") == offset)
            let previous = restarts
            precondition(engine.command(["seek", "2.5", "absolute+exact"]))
            wait("Subtitle cues disagree at 2.5 seconds") {
                restarts > previous && abs(engine.getDouble("time-pos") - 2.5) < 0.01 &&
                    engine.getString("sub-text") == prefix + "zh-Hans" &&
                    engine.getString("secondary-sub-text") == prefix + "en"
            }
        }
        checkTiming(0, prefix: "next-")
        checkTiming(1, prefix: "")
        checkTiming(0, prefix: "next-")
        let sidecar = file.deletingPathExtension().appendingPathExtension("en.srt")
        player.addSubtitle(sidecar)
        player.addSubtitle(sidecar)
        precondition(player.number("track-list/count") == 5)
        precondition(preferences.string(forKey: "subtitle.language") == "en")
        precondition(engine.getString("sid") == second && engine.getString("secondary-sid") == primary)
        precondition(preferences.string(forKey: "subtitle.secondLanguage") == "zh-Hans")
        player.library.isPrivateSession = true
        player.selectSubtitleTrack(second, secondary: true)
        precondition(engine.getString("sid") == primary && engine.getString("secondary-sid") == second)
        precondition(preferences.string(forKey: "subtitle.language") == "en")
        precondition(preferences.string(forKey: "subtitle.secondLanguage") == "zh-Hans")
        player.library.isPrivateSession = false
        player.setSubtitleOption("subtitle.dual", false)
        precondition(engine.getString("secondary-sid") == "no")
        player.setSubtitleOption("subtitle.autoMatch", false)
        preferences.set("no", forKey: "performance.hwdec")
        player.applyMediaSettings(changed: "performance.hwdec")
        load()
        precondition(engine.getString("hwdec-current") == "no")
        precondition(player.number("track-list/count") == 2)
        let external = directory.appendingPathComponent("unrelated.srt")
        player.addSubtitle(external)
        let manual = engine.getString("sid")
        player.addSubtitle(external)
        player.addSubtitle(directory.appendingPathComponent("alias.srt"))
        precondition(player.number("track-list/count") == 3 && engine.getString("sid") == manual)
        for key in AdvancedMedia.defaults.keys { preferences.removeObject(forKey: key) }
        player.applyMediaSettings()
        precondition(engine.getString("vf") == "" && engine.getString("af") == "")
        precondition(engine.getString("hwdec") == "auto-safe")
        player.setSubtitleOption("subtitle.autoMatch", true)
        load()
        wait("Remembered subtitle language not restored") { engine.getString("sub-text") == "en" }
        precondition(player.number("video-out-params/w") == 1920)
        preferences.set("1:1", forKey: "video.crop")
        player.applyMediaSettings(changed: "video.crop")
        wait("Missing renderer crop") { player.number("video-out-params/crop-w") == 1080 }
        precondition(engine.getString("vf") == "" && engine.getString("hwdec-current") == "videotoolbox")
        precondition(engine.getString("target-prim") == "auto")
        player.memoryConstrained = true
        player.applyPacketBudget()
        precondition(player.number("demuxer-readahead-secs") == 1)
        player.memoryConstrained = false
        player.applyPacketBudget()
        precondition(player.number("demuxer-readahead-secs") > 1)
        precondition(player.mediaDecodeInfo().contains("H264"))
        func checkShots(_ preset: String, width: Int, height: Int) {
            preferences.set(preset, forKey: "video.crop")
            player.applyMediaSettings(changed: "video.crop")
            wait("Missing cropped output or external subtitles") {
                engine.getDouble("video-out-params/crop-w") == Double(width) &&
                    engine.getDouble("video-out-params/crop-h") == Double(height) && engine.getString("sub-text") == "en"
            }
            for axis in ["x", "y"] {
                let origin = engine.getDouble("video-out-params/crop-" + axis)
                precondition(origin.truncatingRemainder(dividingBy: 2) == 0, "Unsafe capture offset")
            }
            precondition(engine.getString("vf") == "" && engine.getString("hwdec-current") == "videotoolbox")
            var plain: Data?
            for mode in ["video", "subtitles"] {
                let destination = directory.appendingPathComponent("\(width)x\(height)-\(mode).png")
                let position = engine.getString("sub-pos")
                precondition(engine.command(["screenshot-to-file", destination.path, mode]))
                precondition(engine.getString("sub-pos") == position)
                let data = try! Data(contentsOf: destination)
                let image = NSBitmapImageRep(data: data)!
                precondition(image.pixelsWide == width && image.pixelsHigh == height)
                if mode == "video" { plain = data }
                else { precondition(plain != data, "Missing subtitle overlay") }
            }
        }
        checkShots("9:16", width: 608, height: 1080)
        checkShots("2.35:1", width: 1920, height: 816)
        player.setSubtitleOption("subtitle.dual", true)
        player.setSubtitleOption("subtitle.secondPosition", 0)
        wait("Missing second subtitle for cropped screenshot") {
            engine.getString("secondary-sub-text") == "zh-Hans"
        }
        let single = try! Data(contentsOf: directory.appendingPathComponent("1920x816-subtitles.png"))
        let dual = directory.appendingPathComponent("dual.png")
        precondition(engine.command(["screenshot-to-file", dual.path, "subtitles"]))
        let both = try! Data(contentsOf: dual)
        precondition(single != both && engine.getDouble("secondary-sub-pos") == 0)
        precondition(engine.setString("pause", value: "no"))
        wait("Playback did not start") { engine.getDouble("time-pos") > 0.05 }
        for i in 1...3 {
            let output = directory.appendingPathComponent("burst-\(i).png")
            precondition(engine.command(["screenshot-to-file", output.path, "subtitles"]))
            precondition(engine.getDouble("sub-pos") == 100 && engine.getDouble("secondary-sub-pos") == 0)
            precondition(engine.getString("pause") == "no")
            let frames = engine.renderedFrameCount
            wait("Rendering did not resume after screenshot") { engine.renderedFrameCount > frames }
        }
        player.setSubtitleOption("subtitle.dual", false)
        load(directory.appendingPathComponent("4k.mp4"))
        checkShots("9:16", width: 1216, height: 2160)
        checkShots("2.35:1", width: 3840, height: 1636)
        for (tag, gamma) in [(16, "pq"), (18, "hlg")] {
            load(file.deletingLastPathComponent().appendingPathComponent("transfer-\(tag).mp4"))
            precondition(engine.getString("video-params/gamma") == gamma)
            precondition(engine.getString("tone-mapping") == "bt.2390")
            precondition(engine.getString("target-prim") == "bt.709" && engine.getString("target-trc") == "srgb")
            precondition(engine.getDouble("target-peak") == 203)
        }
        load()
        precondition(engine.getString("tone-mapping") == "auto" && engine.getString("target-prim") == "auto")
        engine.eventHandler = nil
        print("Advanced media smoke passed (1080p/4K hardware crops and screenshots ± subtitles, PQ/HLG to SDR, filters, adaptive cache, hardware/software, dual timing, matching, sidecar deduplication, language memory)")
    }
}
