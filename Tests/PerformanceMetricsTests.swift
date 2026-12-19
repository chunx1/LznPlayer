import Foundation

@main
enum PerformanceMetricsTests {
    static func main() {
        var monitor = PerformanceMonitor()
        func sample(_ t: Double, _ count: UInt64, paused: Bool = false,
                    visible: Bool = true, speed: Double = 1) -> PerformanceMonitor.Reading? {
            monitor.sample(now: t, count: count, visible: visible, paused: paused, speed: speed)
        }
        precondition(sample(0, 250) == .sampling)
        precondition(sample(0.1, 255) == nil)
        precondition(sample(0.5, 280) == .sampling)
        precondition(sample(1, 310) == .rate(60))
        precondition(sample(1.5, 322) == .rate(60))
        precondition(sample(2, 334) == .rate(24))
        precondition(sample(2.1, 335, paused: true) == .paused)
        precondition(sample(5, 335) == .sampling)
        precondition(sample(5.1, 335, visible: false) == .hidden)
        precondition(sample(6, 335) == .sampling)
        precondition(sample(7, 335) == .rate(0))
        precondition(sample(8, 400, speed: 2) == .sampling)
        precondition(sample(9, 440, speed: 2) == .rate(40))
        precondition(sample(10, 3, speed: 2) == .sampling)
        precondition(sample(15, 203, speed: 2) == .sampling)
        monitor.reset()
        precondition(sample(16, 260, speed: 2) == .sampling)

        precondition(PerformanceMetrics.decoder("videotoolbox-copy").contains("硬解"))
        precondition(PerformanceMetrics.decoder("videotoolbox-copy").contains("拷贝"))
        precondition(PerformanceMetrics.decoder("videotoolbox").contains("硬解"))
        precondition(PerformanceMetrics.decoder("no") == "软件解码")
        precondition(PerformanceMetrics.decoder(nil) != "软件解码")
        precondition(PerformanceMetrics.transfer("hlg") == "HLG HDR → SDR")
        precondition(PerformanceMetrics.transfer("pq") == "PQ HDR → SDR")
        precondition(!PerformanceMetrics.transfer("bt.1886").contains("HDR"))

        let strings = ["video-format": "h264", "audio-codec-name": "aac", "hwdec-current": "videotoolbox-copy",
                       "video-params/gamma": "pq"]
        let numbers = ["container-fps": 59.94, "width": 1920.0, "height": 1080.0, "frame-drop-count": 1.0,
                       "decoder-frame-drop-count": 5.0, "demuxer-cache-duration": 6.75, "avsync": -0.012,
                       "audio-params/samplerate": 48000.0]
        let live = PerformanceMetrics(string: { strings[$0] }, number: { numbers[$0] ?? .nan },
                                      rendering: .rate(55.5)).summary
        for text in ["H264", "1920 × 1080", "标称 59.94", "实测渲染 55.5 fps", "输出 1 · 解码 5", "AAC",
                     "48 kHz", "-12.0 ms", "6.75 秒", "PQ HDR → SDR"] {
            precondition(live.contains(text), "Missing \(text)")
        }
        let audio = PerformanceMetrics(string: { strings[$0] }, number: { numbers[$0] ?? .nan },
                                       audioOnly: true).summary
        precondition(audio.contains("AAC") && !audio.contains("丢帧") && !audio.contains("音画差"))
        let unknown = PerformanceMetrics(string: { strings[$0] }, number: { _ in .nan }).summary
        precondition(!unknown.contains("nan") && !unknown.contains("0.00") && unknown.contains("输出 —"))
        print("Performance metrics tests passed")
    }
}
