import CoreGraphics

@main
struct ThumbnailSeekGestureTests {
    static func main() {
        typealias Gesture = ThumbnailSeekGesture
        for fps in [23.976, 24, 25, 29.97, 60, 120] {
            let last = 240 - 1 / fps
            precondition(Gesture.time(at: 0, duration: 240, fps: fps) == 0)
            precondition(Gesture.time(at: 0.25, duration: 240, fps: fps) == 60)
            precondition(Gesture.time(at: 0.99999, duration: 240, fps: fps) == last)
            precondition(Gesture.time(at: 1, duration: 240, fps: fps) == last)
            precondition(Gesture.time(at: 2, duration: 240, fps: fps) == last)
        }
        precondition(Gesture.time(at: 1, duration: 240, fps: 0) == 239.999)
        precondition(Gesture.time(at: 1, duration: 0.01, fps: 30) == 0)
        precondition(Gesture.time(at: .nan, duration: 240, fps: 60) == 0)
        precondition(Gesture.time(at: -1, duration: 240, fps: 60) == 0)
        let bounds = CGRect(x: 0, y: 0, width: 116, height: 65)
        let center = CGPoint(x: 58, y: 7.5)
        var gesture = Gesture()

        for (x, fraction): (CGFloat, Double) in [
            (-2, 0), (0, 0), (8, 0), (33, 0.25), (58, 0.5), (108, 1), (116, 1), (120, 1)
        ] {
            let point = CGPoint(x: x, y: 7)
            precondition(Gesture.fraction(at: point, in: bounds) == fraction)
            let inside = (0...116).contains(x)
            precondition(Gesture.isOnRail(point, in: bounds) == inside)
            gesture.begin(at: point, in: bounds)
            precondition(gesture.finish(at: point, in: bounds) == (inside ? .rail : nil))
        }
        for y: CGFloat in [-0.1, 0, 6, 15, 15.1, 50, 65] {
            precondition(Gesture.isOnRail(CGPoint(x: 58, y: y), in: bounds) == (0...15).contains(y))
        }
        let shifted = bounds.offsetBy(dx: -20, dy: 45)
        let midpoint = CGPoint(x: 38, y: 52.5)
        precondition(Gesture.isOnRail(midpoint, in: shifted))
        precondition(Gesture.fraction(at: midpoint, in: shifted) == 0.5)
        precondition(!Gesture.isOnRail(.zero, in: .zero))
        precondition(Gesture.fraction(at: .zero, in: .zero).isFinite)
        precondition(!Gesture.isOnRail(center, in: CGRect(x: 0, y: 0, width: 80, height: 7)))

        // A release inside the tolerance uses its final position, exactly once.
        precondition(gesture.finish(at: center, in: bounds) == nil)
        gesture.begin(at: center, in: bounds)
        gesture.move(to: CGPoint(x: 60, y: 9.5))
        precondition(gesture.finish(at: CGPoint(x: 61, y: 7.5), in: bounds) == .rail)
        precondition(gesture.finish(at: center, in: bounds) == nil)

        // Crossing the hit area by only one point still requires both ends on the rail.
        let inside = CGPoint(x: 58, y: 15)
        let outside = CGPoint(x: 58, y: 16)
        gesture.begin(at: outside, in: bounds)
        precondition(gesture.finish(at: inside, in: bounds) == nil)
        gesture.begin(at: inside, in: bounds)
        precondition(gesture.finish(at: outside, in: bounds) == nil)

        // Reject a drag even if no intermediate event arrives, or it returns to the start.
        gesture.begin(at: center, in: bounds)
        precondition(gesture.finish(at: CGPoint(x: 61.1, y: 7.5), in: bounds) == nil)
        for excursion in [CGPoint(x: 10, y: 7.5), CGPoint(x: 58, y: 12), CGPoint(x: 60.5, y: 10)] {
            gesture.begin(at: center, in: bounds)
            gesture.move(to: excursion)
            gesture.move(to: center)
            precondition(gesture.finish(at: center, in: bounds) == nil)
        }
        gesture.begin(at: center, in: bounds)
        gesture.cancel()
        precondition(gesture.finish(at: center, in: bounds) == nil)
        gesture.begin(at: center, in: bounds)
        precondition(gesture.finish(at: center, in: bounds) == .rail)
        let image = CGPoint(x: 25, y: 35)
        gesture.begin(at: image, in: bounds)
        precondition(gesture.finish(at: image, in: bounds) == .image)
        gesture.begin(at: image, in: bounds)
        gesture.move(to: CGPoint(x: 65, y: 35))
        precondition(gesture.finish(at: image, in: bounds) == nil)
        gesture.begin(at: image, in: bounds)
        precondition(gesture.finish(at: CGPoint(x: 65, y: 35), in: bounds) == nil)
        for duration in [1.0, 100, 120, 125, 8149, 28_800] {
            for anchor in [0.0, 0.001, 0.15, 0.5, 0.7, 0.998, 1] {
                var fine = ThumbnailFineSeek()
                precondition(fine.fraction(anchor, duration: duration, shift: true) == anchor)
                var previous = -1.0
                for step in 0...1000 {
                    let raw = Double(step) / 1000
                    let mapped = fine.fraction(raw, duration: duration, shift: true)
                    precondition(abs(mapped - anchor) * duration <= 60.0001)
                    precondition(mapped >= previous && (0...1).contains(mapped))
                    previous = mapped
                }
                precondition(fine.fraction(0.42, duration: duration, shift: false) == 0.42)
                precondition(fine.anchor == nil)
            }
        }
        print("ThumbnailSeekGesture tests passed")
    }
}
