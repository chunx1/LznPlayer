import Foundation

enum AdvancedMedia {
    static let frequencies = [60, 250, 1000, 4000, 12000]
    static let defaults: [String: Any] = {
        var values: [String: Any] = [
            "video.brightness": 0, "video.contrast": 0, "video.saturation": 0,
            "video.sharpen": 0.0, "video.crop": "none", "video.mirror": false,
            "audio.voice": false, "audio.normalize": false, "audio.delay": 0.0,
            "performance.hwdec": "auto-safe", "performance.cacheMB": 0, "performance.hdrMapping": "bt.2390"
        ]
        for index in frequencies.indices { values["audio.eq.\(index)"] = 0.0 }
        return values
    }()

    static func amount(_ defaults: UserDefaults, _ key: String, _ limits: ClosedRange<Double>) -> Double {
        let value = defaults.double(forKey: key)
        return value.isFinite ? min(limits.upperBound, max(limits.lowerBound, value)) : 0
    }

    static func videoGraph(_ defaults: UserDefaults) -> String {
        // The output renderer crops without copying decoded image planes.
        // Keep hflip in the video filter chain so subtitles and snapshots stay correct.
        defaults.bool(forKey: "video.mirror") ? graph(["hflip"]) : ""
    }

    static func audioGraph(_ defaults: UserDefaults) -> String {
        var stages = [String]()
        for (index, hz) in frequencies.enumerated() {
            let gain = amount(defaults, "audio.eq.\(index)", -12...12)
            if gain != 0 { stages.append("equalizer=f=\(hz):t=o:w=1.6:g=\(gain)") }
        }
        if defaults.bool(forKey: "audio.voice") {
            stages += ["highpass=f=85", "equalizer=f=2300:t=o:w=1.6:g=4"]
        }
        if defaults.bool(forKey: "audio.normalize") {
            stages.append("dynaudnorm=f=80:g=5:r=0.20:p=0.90:m=5")
        }
        if !stages.isEmpty { stages.append("alimiter=limit=0.97:level=0:latency=1") }
        return graph(stages)
    }

    private static func graph(_ stages: [String]) -> String {
        stages.isEmpty ? "" : "lavfi=[\(stages.joined(separator: ","))]"
    }

    static func decoder(_ defaults: UserDefaults, filtering: Bool) -> String {
        let requested = defaults.string(forKey: "performance.hwdec") ?? "auto-safe"
        if requested == "no" { return "no" }
        // CPU-side filters need an accessible decoded frame.
        return filtering || requested == "videotoolbox-copy" ? "videotoolbox-copy" : "auto-safe"
    }
}

extension PlayerController {
    /// Set only the affected pipeline. Rebuilding the audio/video chain on
    /// unrelated slider changes would interrupt playback unnecessarily.
    func applyMediaSettings(changed key: String? = nil) {
        func changed(_ names: String...) -> Bool {
            guard let key else { return true }
            if key.hasPrefix("reset.") {
                let prefix = key.dropFirst("reset.".count) + "."
                return names.contains { $0.hasPrefix(prefix) }
            }
            return names.contains(key)
        }
        var failed = false
        func set(_ property: String, _ value: String) {
            if engine.getString(property) != value && !engine.setString(property, value: value) {
                failed = true
            }
        }
        for name in ["brightness", "contrast", "saturation"] where changed("video." + name) {
            set(name, String(Int(AdvancedMedia.amount(defaults, "video." + name, -100...100))))
        }
        if changed("video.sharpen") {
            set("sharpen", String(AdvancedMedia.amount(defaults, "video.sharpen", -1...2)))
        }
        if changed("video.mirror", "performance.hwdec") {
            let filter = AdvancedMedia.videoGraph(defaults)
            // Drop CPU filters before switching back to direct hardware output.
            if filter.isEmpty { set("vf", "") }
            set("hwdec", AdvancedMedia.decoder(defaults, filtering: !filter.isEmpty))
            if !filter.isEmpty && changed("video.mirror") { set("vf", filter) }
        }
        if changed("audio.voice", "audio.normalize") || key?.hasPrefix("audio.eq.") == true {
            set("af", AdvancedMedia.audioGraph(defaults))
        }
        if changed("audio.delay") {
            set("audio-delay", String(AdvancedMedia.amount(defaults, "audio.delay", -5...5)))
        }
        if changed("performance.cacheMB") { applyPacketBudget() }
        if changed("video.crop", "performance.hdrMapping") { applyOutputSettings() }
        if key == nil || key == "reset.subtitles" || key?.hasPrefix("subtitle.") == true {
            applySubtitleSettings(changed: key == "reset.subtitles" ? "subtitle.language" : key)
        }
        if failed { ui.show("当前引擎无法应用部分播放设置") }
    }

    func applyPacketBudget() {
        let budget = PacketBudget(
            requestedMB: defaults.integer(forKey: "performance.cacheMB"),
            fileBytes: loaded ? number("file-size") : 0, duration: loaded ? number("duration") : 0,
            pressure: memoryConstrained, memoryGB: ProcessInfo.processInfo.physicalMemory >> 30)
        guard budget != packetBudget else { return }
        let options = [
            ("demuxer-max-bytes", "\(budget.ahead)MiB"),
            ("demuxer-max-back-bytes", "\(budget.behind)MiB"),
            ("demuxer-readahead-secs", String(budget.seconds)),
            ("demuxer-seekable-cache", memoryConstrained ? "no" : "yes"),
            ("cache", budget.manual && !memoryConstrained ? "yes" : "auto")
        ]
        for (name, value) in options where !engine.setString(name, value: value) {
            ui.show("无法应用缓存设置")
            return
        }
        packetBudget = budget
    }

    /// Only apply an explicit SDR target to HDR input. Reset the target on
    /// file changes, including transitions from HDR to untagged SDR.
    func applyOutputSettings() {
        let preset = defaults.string(forKey: "video.crop")
        var crop = ""
        if loaded, preset != "none" {
            crop = PlaybackTuning.crop(preset, width: number("video-params/w"),
                                       height: number("video-params/h"), pixelAspect: number("video-params/par"))
        }
        let curve = PlaybackTuning.toneMap(source: loaded ? engine.getString("video-params/gamma") : nil,
                                           preference: defaults.string(forKey: "performance.hdrMapping"))
        let standard = curve == "auto"
        let options = [("video-crop", crop), ("tone-mapping", curve),
                       ("target-prim", standard ? "auto" : "bt.709"),
                       ("target-trc", standard ? "auto" : "srgb"),
                       ("target-peak", standard ? "auto" : "203")]
        for (name, value) in options where engine.getString(name) != value {
            if name == "target-peak", let peak = Double(value), engine.getDouble(name) == peak { continue }
            if !engine.setString(name, value: value) { ui.show("无法应用画面输出设置") }
        }
    }

    func prepareMediaFile() {
        applyOutputSettings()
        // Numeric track IDs refer to the previous file, never to a language.
        engine.setString("secondary-sid", value: "no")
        engine.setString("sid", value: "auto")
        engine.setString("sub-auto", value: defaults.bool(forKey: "subtitle.autoMatch") ? "fuzzy" : "no")
    }

    func mediaFileLoaded() {
        applyPacketBudget()
        applyOutputSettings()
        applyMediaSettings(changed: "audio.delay")
        choosePreferredSubtitle()
    }

    func mediaDecodeInfo() -> String {
        guard loaded else { return "打开媒体后显示实际解码信息" }
        return PerformanceMetrics(string: engine.getString, number: engine.getDouble).summary
    }
}
