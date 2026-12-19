import CoreGraphics

@main struct DropTargetTests {
    static func main() {
        for height in [330.0, 561.0, 901.0] {
            let video = CGRect(x: 0, y: 8, width: 970, height: height)
            func target(_ x: CGFloat, _ y: CGFloat, _ sub: Bool = false) -> DropTarget {
                .resolve(CGPoint(x: x, y: y), in: video, subtitlesOnly: sub)
            }
            precondition(target(60, video.maxY - 1) == .play)
            precondition(target(625, video.midY + 0.1) == .play)
            precondition(target(625, video.midY - 0.1) == .append)
            precondition(target(10, video.minY) == .append)
            precondition(target(1050, video.maxY - 10) == .append)
            precondition(target(625, video.minY, true) == .subtitle)
            precondition(target(1050, video.maxY, true) == .subtitle)
        }
        print("DropTarget tests passed")
    }
}
