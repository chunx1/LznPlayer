import CoreGraphics

struct PlaylistGeometry {
    static let width: CGFloat = 316
    static let minimumVideoWidth: CGFloat = 480
    static let compactVideoWidth: CGFloat = 300
    static let compactWidth: CGFloat = 240

    static func opening(_ frame: CGRect, in screen: CGRect) -> CGRect {
        var expanded = frame
        expanded.size.width += width
        return fitted(expanded, in: screen)
    }

    static func closing(_ frame: CGRect, openedFrom original: CGRect?, expanded: CGRect?,
                        in screen: CGRect, minimumWidth: CGFloat = minimumVideoWidth) -> CGRect {
        // Opening near a screen edge may have displaced or narrowed the video.
        // Undo that adjustment only if the user has left the window untouched.
        if let original, let expanded, frame == expanded {
            return fitted(original, in: screen)
        }
        var collapsed = frame
        collapsed.size.width = max(minimumWidth, frame.width - sidebarWidth(in: frame.width))
        return fitted(collapsed, in: screen)
    }

    static func sidebarWidth(in totalWidth: CGFloat) -> CGFloat {
        guard totalWidth > 0 else { return 0 }
        // At least 300 points for video once both panes fit their compact widths.
        return min(totalWidth, width, max(compactWidth, totalWidth - compactVideoWidth))
    }

    static func fitted(_ frame: CGRect, in screen: CGRect) -> CGRect {
        let w = min(frame.width, screen.width)
        let h = min(frame.height, screen.height)
        let x = max(screen.minX, min(frame.minX, screen.maxX - w))
        let y = max(screen.minY, min(frame.minY, screen.maxY - h))
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

/// Sizes are in screen points. The full-size content view includes the title
/// strip, but the right-hand playlist sits outside the video rectangle.
struct VideoWindowGeometry {
    let screen: CGRect
    let sidebar: Bool
    let mini: Bool
    let aspect: CGFloat

    static func displayAspect(width: Double, height: Double, rotation: Double) -> CGFloat? {
        guard width > 0, height > 0, width.isFinite, height.isFinite else { return nil }
        let sideways = abs(rotation.truncatingRemainder(dividingBy: 180)) == 90
        let ratio = sideways ? height / width : width / height
        guard ratio > 0, ratio.isFinite else { return nil }
        return ratio
    }

    func videoWidth(_ total: CGFloat) -> CGFloat {
        total - (sidebar ? PlaylistGeometry.sidebarWidth(in: total) : 0)
    }

    // In a small window the playlist itself can compress from 316 to 240.
    private func totalWidth(_ video: CGFloat) -> CGFloat {
        guard sidebar else { return video }
        let panel = video < PlaylistGeometry.compactVideoWidth ? PlaylistGeometry.compactWidth : PlaylistGeometry.width
        return min(screen.width, video + panel)
    }

    private var maximumWidth: CGFloat { min(videoWidth(screen.width), screen.height * aspect) }
    private var minimumWidth: CGFloat {
        let width: CGFloat = mini ? 220 : (aspect < 1 ? PlaylistGeometry.compactVideoWidth : PlaylistGeometry.minimumVideoWidth)
        return min(maximumWidth, max(width, (mini ? 132 : 210) * aspect))
    }

    var minimumSize: CGSize {
        CGSize(width: totalWidth(minimumWidth), height: minimumWidth / aspect)
    }

    private func size(videoWidth: CGFloat) -> CGSize {
        let width = min(maximumWidth, max(minimumWidth, videoWidth))
        return CGSize(width: totalWidth(width), height: width / aspect)
    }

    /// Keep the grabbed edge authoritative through rounding, repeated
    /// proposals and direction changes. For corners, use the larger movement.
    func resized(_ proposed: CGSize, from start: CGSize, current: CGSize? = nil,
                 drag: VideoResizeDrag? = nil) -> CGSize {
        if let drag {
            if drag.horizontal == 0 { return size(videoWidth: proposed.height * aspect) }
            if drag.vertical == 0 { return size(videoWidth: videoWidth(proposed.width)) }
        }
        if let current, proposed != current {
            if proposed.height == current.height { return size(videoWidth: videoWidth(proposed.width)) }
            if proposed.width == current.width { return size(videoWidth: proposed.height * aspect) }
        }
        let dx = abs(proposed.width - start.width)
        let dy = abs(proposed.height - start.height)
        return size(videoWidth: dx >= dy * aspect ? videoWidth(proposed.width) : proposed.height * aspect)
    }

    func anchoredFrame(_ target: CGSize, for drag: VideoResizeDrag) -> CGRect {
        let start = drag.start
        let dx = start.width - target.width
        let dy = start.height - target.height
        let x = start.minX + dx * (1 - drag.horizontal) / 2
        let y = start.minY + dy * (1 - drag.vertical) / 2
        return PlaylistGeometry.fitted(CGRect(x: x, y: y, width: target.width, height: target.height), in: screen)
    }

    func fitted(_ frame: CGRect, preferredLongEdge: CGFloat? = nil) -> CGRect {
        // AppKit's upper left is (minX, maxY). Limit the size before placing
        // the frame so a taller or wider movie cannot push that corner away.
        // Recover a usable origin if a display was disconnected or the user
        // dragged most of the window offscreen.
        let minimum = minimumSize
        let left = max(screen.minX, min(frame.minX, screen.maxX - min(frame.width, minimum.width)))
        let top = min(screen.maxY, max(frame.maxY, screen.minY + min(frame.height, minimum.height)))
        let room = CGRect(x: left, y: screen.minY, width: screen.maxX - left, height: top - screen.minY)
        let anchored = VideoWindowGeometry(screen: room, sidebar: sidebar, mini: mini, aspect: aspect)
        guard anchored.maximumWidth > 0 else { return PlaylistGeometry.fitted(frame, in: screen) }
        let longEdge = preferredLongEdge ?? max(videoWidth(frame.width), frame.height)
        let fitted = anchored.size(videoWidth: longEdge * min(1, aspect))
        // Preserve an already pixel-aligned frame when reopening the playlist.
        if screen.contains(frame), abs(fitted.width - frame.width) < 0.5,
           abs(fitted.height - frame.height) < 0.5 { return frame }
        return CGRect(x: left, y: top - fitted.height, width: fitted.width, height: fitted.height)
    }
}

/// AppKit starts live resize after the pointer has already moved. Record
/// the grab in window coordinates and measure subsequent motion on screen.
struct VideoResizeDrag {
    let start: CGRect
    let horizontal: CGFloat   // -1 left, 0 middle, 1 right
    let vertical: CGFloat     // -1 bottom, 0 middle, 1 top
    private let origin: CGPoint
    var pointer: CGPoint

    init?(frame: CGRect, point: CGPoint) {
        guard CGRect(origin: .zero, size: frame.size).insetBy(dx: -12, dy: -12).contains(point) else { return nil }
        func edge(_ p: CGFloat, _ length: CGFloat) -> CGFloat {
            p <= 12 ? -1 : (p >= length - 12 ? 1 : 0)
        }
        horizontal = edge(point.x, frame.width)
        vertical = edge(point.y, frame.height)
        guard horizontal != 0 || vertical != 0 else { return nil }
        start = frame
        origin = CGPoint(x: frame.minX + point.x, y: frame.minY + point.y)
        pointer = origin
    }

    var proposed: CGSize {
        CGSize(width: start.width + horizontal * (pointer.x - origin.x),
               height: start.height + vertical * (pointer.y - origin.y))
    }
}
