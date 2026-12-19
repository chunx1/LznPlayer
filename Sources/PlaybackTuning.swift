import Foundation

/// Budget compressed packets, not decoded video surfaces. Manual caps keep
/// their previous forward/backward split. Pressure relief never edits preferences.
struct PacketBudget: Equatable {
    let ahead: Int
    let behind: Int
    let seconds: Int
    let manual: Bool

    init(requestedMB: Int, fileBytes: Double, duration: Double, pressure: Bool, memoryGB: UInt64) {
        let rate = duration > 0 ? fileBytes / (1024 * 1024 * duration) : 0
        let mibPerSecond = rate.isFinite ? min(2048, max(0, rate)) : 0
        manual = requestedMB > 0
        let total: Int
        if pressure {
            total = 32
        } else if manual {
            total = min(1024, max(32, requestedMB))
        } else {
            let ceiling = memoryGB >= 24 ? 384 : memoryGB >= 12 ? 192 : 96
            // Target about 24 seconds of packets, bounded for very high bitrates.
            let desired = mibPerSecond > 0 ? Int(ceil(mibPerSecond * 24 / 16)) * 16 : 96
            total = min(ceiling, max(48, desired))
        }
        behind = manual ? total / 4 : total / 3
        ahead = total - behind
        seconds = pressure ? 1 : min(8, max(1, Int(Double(ahead) / max(1, mibPerSecond))))
    }
}

enum PlaybackTuning {
    static func crop(_ preset: String?, width: Double, height: Double, pixelAspect: Double) -> String {
        let ratios = ["16:9": 16.0/9, "4:3": 4.0/3, "2.35:1": 2.35, "1:1": 1.0, "9:16": 9.0/16]
        guard let ratio = ratios[preset ?? ""], (2...131072).contains(width),
              (2...131072).contains(height) else { return "" }
        let par = (0.01...100).contains(pixelAspect) ? pixelAspect : 1
        // mpv's screenshot path crops the decoded frame before conversion to
        // RGB. For 4:2:0 the top and left offsets must both be even. Round
        // each symmetric inset to a chroma sample, including on portrait input.
        func inset(_ source: Double, _ wanted: Double) -> Int {
            Int((max(0, source - wanted) / 4).rounded()) * 2
        }
        let x = inset(width, height * ratio / par)
        let y = inset(height, width * par / ratio)
        let w = Int(width) / 2 * 2 - 2 * x
        let h = Int(height) / 2 * 2 - 2 * y
        guard w >= 2 && h >= 2 && (w < Int(width) || h < Int(height)) else { return "" }
        let size = "\(w)x\(h)"
        // With an odd source dimension, leave the spare pixel on the right
        // or bottom instead of relying on the renderer's centering rule.
        return Int(width).isMultiple(of: 2) && Int(height).isMultiple(of: 2) ? size : "\(size)+\(x)+\(y)"
    }

    static func toneMap(source: String?, preference: String?) -> String {
        guard let source, ["pq", "smpte2084", "hlg", "arib-std-b67"].contains(source.lowercased()),
              let preference, ["bt.2390", "hable", "mobius"].contains(preference) else { return "auto" }
        return preference
    }
}
