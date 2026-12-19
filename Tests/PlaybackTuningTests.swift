import Foundation

@main enum PlaybackTuningTests {
    static func main() {
        let bytes = 1024.0 * 1024
        func budget(_ rate: Double, manual: Int = 0, pressure: Bool = false, gb: UInt64 = 48) -> PacketBudget {
            PacketBudget(requestedMB: manual, fileBytes: rate*60*bytes, duration: 60, pressure: pressure, memoryGB: gb)
        }
        let sd = budget(0.1), hd = budget(8), huge = budget(8000), small = budget(100, gb: 8)
        precondition(sd.ahead + sd.behind == 48 && hd.ahead > sd.ahead)
        precondition(huge.ahead + huge.behind == 384 && small.ahead + small.behind == 96)
        precondition(budget(.nan).ahead == 64 && budget(1, manual: 64).ahead == 48)
        precondition(budget(6, manual: 1024, pressure: true).seconds == 1)
        precondition(budget(6, manual: 1024, pressure: true).ahead == 24)
        precondition(PlaybackTuning.crop("1:1", width: 3840, height: 2160, pixelAspect: 1) == "2160x2160")
        precondition(PlaybackTuning.crop("16:9", width: 1080, height: 1920, pixelAspect: 1) == "1080x608")
        precondition(PlaybackTuning.crop("9:16", width: 1920, height: 1080, pixelAspect: 1) == "608x1080")
        precondition(PlaybackTuning.crop("9:16", width: 3840, height: 2160, pixelAspect: 1) == "1216x2160")
        precondition(PlaybackTuning.crop("2.35:1", width: 3840, height: 2160, pixelAspect: 1) == "3840x1636")
        precondition(PlaybackTuning.crop("1:1", width: 1921, height: 1081, pixelAspect: 1) == "1080x1080+420+0")
        for (width, height) in [(1920, 1080), (3840, 2160), (854, 480), (1280, 718), (1080, 1920)] {
            for ratio in ["16:9", "4:3", "2.35:1", "1:1", "9:16"] {
                let size = PlaybackTuning.crop(ratio, width: Double(width), height: Double(height), pixelAspect: 1)
                guard !size.isEmpty else { continue }
                let dimensions = size.split(separator: "x").compactMap { Int($0) }
                precondition(dimensions.count == 2)
                precondition((width - dimensions[0]).isMultiple(of: 4))
                precondition((height - dimensions[1]).isMultiple(of: 4))
            }
        }
        precondition(PlaybackTuning.crop("4:3", width: 720, height: 576, pixelAspect: 16.0/15).isEmpty)
        precondition(PlaybackTuning.crop("9:16", width: .nan, height: 0, pixelAspect: .infinity).isEmpty)
        precondition(PlaybackTuning.toneMap(source: "hlg", preference: "bt.2390") == "bt.2390")
        precondition(PlaybackTuning.toneMap(source: "pq", preference: "hable") == "hable")
        precondition(PlaybackTuning.toneMap(source: "bt.1886", preference: "hable") == "auto")
        print("Playback tuning passed (cache budgets, memory pressure, pixel aspect, HDR selection)")
    }
}
