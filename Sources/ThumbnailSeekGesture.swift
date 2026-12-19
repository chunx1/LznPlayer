import CoreGraphics

/// A rail click commits a seek. Once a drag starts, it stays preview-only.
struct ThumbnailSeekGesture {
    enum Click { case image, rail }
    private var start: CGPoint?

    static func fraction(at point: CGPoint, in bounds: CGRect) -> Double {
        let railWidth = max(1, bounds.width - 16)
        let position = (point.x - bounds.minX - 8) / railWidth
        return Double(max(0, min(1, position)))
    }

    /// The end of the rail represents the last frame, not the instant after it.
    /// Use the same fallback as MotFrameReader for sources without a frame rate.
    static func time(at fraction: Double, duration: Double, fps: Double) -> Double {
        guard fraction.isFinite, duration.isFinite, duration > 0 else { return 0 }
        let interval = fps.isFinite && fps > 0 ? 1 / fps : 0.001
        return min(max(0, duration - interval), max(0, fraction) * duration)
    }

    static func isOnRail(_ point: CGPoint, in bounds: CGRect) -> Bool {
        // The thumbnail uses unflipped coordinates. Extend the hit area to the
        // side edges so both endpoints are easy to select on small thumbnails.
        !bounds.isEmpty && point.x >= bounds.minX && point.x <= bounds.maxX
            && point.y >= bounds.minY && point.y <= min(bounds.minY + 15, bounds.maxY)
    }

    mutating func begin(at point: CGPoint, in bounds: CGRect) {
        start = bounds.contains(point) || Self.isOnRail(point, in: bounds) ? point : nil
    }

    mutating func move(to point: CGPoint) {
        guard let start else { return }
        if hypot(point.x - start.x, point.y - start.y) > 3 { cancel() }
    }

    mutating func finish(at point: CGPoint, in bounds: CGRect) -> Click? {
        move(to: point) // Mouse-up may be the only event after mouse-down.
        defer { cancel() }
        guard let start else { return nil }
        let rail = Self.isOnRail(point, in: bounds)
        guard Self.isOnRail(start, in: bounds) == rail else { return nil }
        if rail { return .rail }
        return bounds.contains(point) ? .image : nil
    }

    mutating func cancel() {
        start = nil
    }
}

/// Holding Shift anchors the current time to the pointer. Each side of the
/// rail spans at most a minute, including when close to either endpoint.
struct ThumbnailFineSeek {
    private(set) var anchor: Double?

    mutating func fraction(_ raw: Double, duration: Double, shift: Bool) -> Double {
        let x = max(0, min(1, raw))
        guard shift, duration.isFinite, duration > 0 else {
            anchor = nil
            return x
        }
        let center = anchor ?? x
        anchor = center
        let side = x < center ? center : 1 - center
        guard side > 0 else { return center }
        return center + (x - center) * min(1, 60 / (duration * side))
    }
}
