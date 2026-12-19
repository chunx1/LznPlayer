import Foundation

/// Samples renders on the monotonic clock. Neither the source frame rate nor
/// the speed setting is an observation of what the renderer actually drew.
struct PerformanceMonitor {
    enum Reading: Equatable {
        case sampling, paused, hidden, rate(Double)

        var text: String {
            switch self {
            case .sampling: return "采样中"
            case .paused: return "已暂停"
            case .hidden: return "窗口不可见"
            case .rate(let fps): return String(format: "%.1f fps", fps)
            }
        }
    }

    private var start: (seconds: Double, count: UInt64)?
    private var lastUpdate: Double?
    private var lastSpeed = 1.0
    private var reading = Reading.sampling

    mutating func reset() { self = PerformanceMonitor() }

    /// Returns nil between display updates, so no mpv properties need polling.
    mutating func sample(now: Double, count: UInt64, visible: Bool, paused: Bool,
                         speed: Double, force: Bool = false) -> Reading? {
        let state: Reading = paused ? .paused : visible ? .sampling : .hidden
        let wasRunning = start != nil
        let changed = (state == .sampling ? !wasRunning : state != reading) || lastSpeed != speed
        if let lastUpdate, !force && !changed && now >= lastUpdate && now - lastUpdate < 0.5 { return nil }
        lastUpdate = now
        lastSpeed = speed
        guard state == .sampling else {
            start = nil
            reading = state
            return state
        }
        if let base = start, !changed, count >= base.count, (0...3).contains(now - base.seconds) {
            let elapsed = now - base.seconds
            if elapsed >= 1 {
                reading = .rate(Double(count - base.count) / elapsed)
                start = (now, count)
            }
        } else {
            start = (now, count)
            reading = .sampling
        }
        return reading
    }
}

/// Shared presentation for the video overlay and the live performance page.
/// mpv uses NaN for missing numeric properties. Keep that distinct from zero.
struct PerformanceMetrics {
    struct Row: Equatable {
        let name, value: String
    }
    private(set) var rows: [Row] = []
    var summary: String { rows.map { $0.name + "　" + $0.value }.joined(separator: "\n") }

    static func decoder(_ current: String?) -> String {
        switch current?.lowercased() {
        case "videotoolbox-copy": return "VideoToolbox 硬解（拷贝）"
        case "videotoolbox": return "VideoToolbox 硬解"
        case "no": return "软件解码"
        case nil, "", "unknown": return "待确认"
        default: return current ?? "待确认"
        }
    }

    static func transfer(_ gamma: String) -> String {
        switch gamma.lowercased() {
        case "pq", "smpte2084": return "PQ HDR → SDR"
        case "hlg", "arib-std-b67": return "HLG HDR → SDR"
        default: return gamma.uppercased()
        }
    }

    init(string: (String) -> String?, number: (String) -> Double,
         rendering: PerformanceMonitor.Reading = .sampling, audioOnly: Bool = false) {
        func text(_ key: String) -> String? {
            guard let value = string(key), !value.isEmpty else { return nil }
            return value
        }
        func count(_ key: String) -> String {
            let value = number(key)
            return value.isFinite && value >= 0 ? String(format: "%.0f", value) : "—"
        }
        let video = audioOnly ? nil : text("video-format")
        if let video {
            let dimensions = count("width") + " × " + count("height")
            rows.append(Row(name: "视频", value: video.uppercased() + " · " + dimensions))
            rows.append(Row(name: "解码", value: Self.decoder(text("hwdec-current"))))
            if let gamma = text("video-params/gamma") {
                rows.append(Row(name: "传递函数", value: Self.transfer(gamma)))
            }
            let source = number("container-fps")
            let nominal = source.isFinite && source > 0 ? String(format: "%.2f", source) : "—"
            rows.append(Row(name: "帧率", value: "标称 \(nominal) · 实测渲染 \(rendering.text)"))
            rows.append(Row(name: "丢帧", value: "输出 \(count("frame-drop-count")) · 解码 \(count("decoder-frame-drop-count"))"))
        }
        if let audio = text("audio-codec-name") {
            let hz = number("audio-params/samplerate")
            let rate = hz.isFinite && hz > 0 ? String(format: " · %g kHz", hz / 1000) : ""
            rows.append(Row(name: "音频", value: audio.uppercased() + rate))
            if video != nil {
                let sync = number("avsync") * 1000
                rows.append(Row(name: "音画差", value: sync.isFinite ? String(format: "%+.1f ms", sync) : "—"))
            }
        }
        let cache = number("demuxer-cache-duration")
        rows.append(Row(name: "缓存预读", value: cache.isFinite && cache >= 0 ? String(format: "%.2f 秒", cache) : "—"))
    }
}
