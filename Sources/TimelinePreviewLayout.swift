import CoreGraphics

enum TimelinePreviewLayout {
    private static let gap: CGFloat = 6
    private static let tipHeight: CGFloat = 26
    static let titleInset: CGFloat = 47

    private static func cardHeight(_ width: CGFloat) -> CGFloat {
        ((width - 10) * 9 / 16).rounded() + 29
    }

    /// Reserve space before dragging, so showing the preview never moves the
    /// slider under the pointer. In a short window keep 40 pt of drag travel
    /// where possible, with the time label as the last fallback.
    static func headroom(available: CGFloat) -> CGFloat {
        let margins = titleInset + 2 * gap
        return min(margins + cardHeight(120), max(margins + tipHeight, available - 40))
    }

    /// AppKit coordinates. The lower edge follows the controls; only the
    /// video edges and title strip can constrain the card, never subtitle cues.
    static func fit(in video: CGRect, controls: CGRect, anchorX: CGFloat, width: CGFloat,
                    timeWidth: CGFloat, topInset: CGFloat) -> CGRect {
        let left = video.minX + 8, right = video.maxX - 8
        let y = max(video.minY, controls.maxY) + gap
        let space = video.maxY - max(topInset, 0) - gap - y
        guard !video.isEmpty, !video.isInfinite, !controls.isEmpty, !controls.isInfinite,
              [left, right, y, space, anchorX, topInset, width, timeWidth].allSatisfy(\.isFinite),
              width >= 0, timeWidth > 0, right - left >= timeWidth, space >= tipHeight else { return .zero }

        // Round down to the largest width whose rounded 16:9 image and
        // fixed padding/time label fit the space above the slider.
        let limit = ceil((floor(space) - 29 + 0.5) * 16 / 9 + 10) - 1
        let fitted = min(width, right - left, limit)
        let image = fitted >= max(timeWidth, min(80, width))
        let w = image ? fitted : timeWidth
        let x = min(max(anchorX - w / 2, left), right - w)
        return CGRect(x: x, y: y, width: w, height: image ? cardHeight(w) : tipHeight)
    }
}
