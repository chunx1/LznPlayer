import CoreGraphics

enum DropTarget: Equatable {
    case play, append, subtitle

    /// AppKit's video surface has its origin at the lower left.
    static func resolve(_ point: CGPoint, in video: CGRect, subtitlesOnly: Bool) -> Self {
        if subtitlesOnly { return .subtitle }
        if point.x >= video.maxX { return .append }
        return point.y >= video.midY ? .play : .append
    }
}
