import Foundation

/// Track requested positions independently from libmpv's last decoded frame.
/// A short click only needs an exact seek on release. Fast motion can tolerate
/// coarse frames but the last target must never be approximated.
struct SeekPacing {
    private var lastNudge: Double?
    private var lastRequest: Double?
    private var lastPreview: Double?
    private var down: Double?
    private(set) var resumeAfterDrag = false
    private(set) var exactTarget: Double?
    var dragging: Bool { down != nil }

    mutating func beginDrag(at now: Double, playing: Bool) {
        self = SeekPacing()
        down = now
        resumeAfterDrag = playing
    }
    mutating func preview(at now: Double, target: Double, fine: Bool) -> Bool {
        guard let down, now - down >= 0.032 else { return false }
        let age = now - (lastRequest ?? -.infinity)
        if let lastPreview {
            let movement = abs(lastPreview - target)
            let threshold = fine ? 0.15 : 1.25
            guard movement > 0.001, age >= 0.058, movement >= threshold || age >= 0.165 else { return false }
        }
        lastPreview = target
        lastRequest = now
        exactTarget = nil
        return true
    }
    mutating func markExact(_ target: Double) {
        exactTarget = target
        lastPreview = target
    }

    enum Request { case exact, preview, wait }
    mutating func nudge(at now: Double) -> Request {
        exactTarget = nil
        defer { lastNudge = now }
        if let lastNudge, now - lastNudge < 0.14 {
            if let lastRequest, now - lastRequest < 0.09 { return .wait }
            lastRequest = now
            return .preview
        }
        lastRequest = now
        return .exact
    }
}
