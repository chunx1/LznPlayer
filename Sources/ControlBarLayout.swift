import CoreGraphics

/// The allowable origins exclude the sidebar, window edges and the title
/// strip, plus a compact timeline preview, even when they are hidden.
struct ControlBarLayout {
    private let size: CGSize
    private let travel: CGRect
    private let home: CGPoint

    init(video: CGRect) {
        let w = video.width, h = video.height
        let width = min(w, min(644, max(284, w - 44)))
        let height = min(h, 78)
        let side = min(8, (w - width) / 2)
        let bottom = min(8, h - height)
        let available = h - height - bottom
        let headroom = TimelinePreviewLayout.headroom(available: available)
        size = CGSize(width: width, height: height)
        travel = CGRect(x: video.minX + side, y: video.minY + bottom,
                        width: max(0, w - width - 2 * side),
                        height: max(0, available - headroom))
        home = CGPoint(x: travel.midX, y: min(travel.maxY, video.minY + min(29, round(h * 0.049))))
    }

    // Keep the same relative position when a sidebar opens or the window
    // changes size. Only the surface owns this value, for this session.
    func position(for origin: CGPoint, previous: CGPoint?) -> CGPoint {
        func fraction(_ delta: CGFloat, _ range: CGFloat, fallback: CGFloat) -> CGFloat {
            range > 0 ? min(1, max(0, delta / range)) : fallback
        }
        return CGPoint(x: fraction(origin.x - travel.minX, travel.width, fallback: previous?.x ?? 0.5),
                       y: fraction(origin.y - travel.minY, travel.height, fallback: previous?.y ?? 0))
    }

    func frame(at position: CGPoint?, returnProgress: CGFloat = 0) -> CGRect {
        guard let position else { return CGRect(origin: home, size: size) }
        let x = min(travel.maxX, (travel.minX + position.x * travel.width).rounded())
        let y = min(travel.maxY, (travel.minY + position.y * travel.height).rounded())
        // Recompute both ends in the current video area if the window is resized.
        return CGRect(x: x + (home.x - x) * returnProgress, y: y + (home.y - y) * returnProgress,
                      width: size.width, height: size.height)
    }

    /// Place the readout in the tallest available space along either side.
    /// Keep it on the left and near the top when the full size will fit.
    static func readout(in video: CGRect, height: CGFloat, obstacles: [CGRect]) -> CGRect {
        let margin: CGFloat = video.width < 380 ? 8 : 18
        let width = min(356, max(0, video.width - 2 * margin))
        let blocked = obstacles.map { $0.insetBy(dx: -8, dy: -8) }.sorted { $0.maxY > $1.maxY }
        var best = CGRect.zero
        for x in [video.minX + margin, video.maxX - margin - width] {
            var top = video.maxY - 46
            func consider(downTo bottom: CGFloat) {
                let h = min(height, top - max(bottom, video.minY + 8))
                if h > best.height {
                    best = CGRect(x: x, y: top - h, width: width, height: h)
                }
            }
            for rect in blocked where rect.minX < x + width && rect.maxX > x {
                consider(downTo: rect.maxY)
                top = min(top, rect.minY)
            }
            consider(downTo: video.minY + 8)
            if best.height == height { break }
        }
        return best
    }
}
