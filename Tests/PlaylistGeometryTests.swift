import CoreGraphics

@main
struct PlaylistGeometryTests {
    static func main() {
        typealias Geometry = PlaylistGeometry
        let screen = CGRect(x: 0, y: 38, width: 1440, height: 844)
        let original = CGRect(x: 100, y: 80, width: 960, height: 560)
        let opened = Geometry.opening(original, in: screen)
        precondition(opened == CGRect(x: 100, y: 80, width: 1276, height: 560))
        precondition(Geometry.closing(opened, openedFrom: original, expanded: opened, in: screen) == original)

        // Preserve fractional coordinates and undo the leftward shift at the right edge.
        let right = original.offsetBy(dx: 379.5, dy: 10.5)
        let shifted = Geometry.opening(right, in: screen)
        precondition(shifted.maxX == screen.maxX && shifted.minY == right.minY)
        precondition(shifted.width == right.width + 316)
        precondition(Geometry.closing(shifted, openedFrom: right, expanded: shifted, in: screen) == right)

        let moved = shifted.offsetBy(dx: -120, dy: 42)
        let afterMove = Geometry.closing(moved, openedFrom: right, expanded: shifted, in: screen)
        precondition(afterMove.origin == moved.origin && afterMove.size == right.size)
        let resized = CGRect(x: 135, y: 80, width: 1120, height: 720)
        let afterResize = Geometry.closing(resized, openedFrom: original, expanded: opened, in: screen)
        precondition(afterResize == CGRect(x: 135, y: 80, width: 804, height: 720))
        precondition(Geometry.closing(resized, openedFrom: nil, expanded: nil, in: screen) == afterResize)

        let second = CGRect(x: -1280, y: -150, width: 1280, height: 770)
        let wide = CGRect(x: -1250, y: -110, width: 1160, height: 700)
        let fullWidth = Geometry.opening(wide, in: second)
        precondition(fullWidth == CGRect(x: -1280, y: -110, width: 1280, height: 700))
        precondition(Geometry.closing(fullWidth, openedFrom: wide, expanded: fullWidth, in: second) == wide)
        precondition(Geometry.closing(fullWidth, openedFrom: original, expanded: opened, in: second)
                     == CGRect(x: -1280, y: -110, width: 964, height: 700))

        let compact = CGRect(x: 0, y: 20, width: 600, height: 460)
        precondition(Geometry.opening(original, in: compact) == compact)
        precondition(Geometry.closing(compact, openedFrom: nil, expanded: nil, in: compact)
                     == CGRect(x: 0, y: 20, width: 480, height: 460))
        let tiny = CGRect(x: -800, y: 12, width: 420, height: 320)
        precondition(Geometry.closing(tiny, openedFrom: nil, expanded: nil, in: tiny) == tiny)
        precondition(Geometry.closing(opened, openedFrom: original, expanded: opened, in: tiny) == tiny)
        precondition(Geometry.opening(original, in: .zero) == .zero)

        for (total, expected): (CGFloat, CGFloat) in [
            (-1, 0), (0, 0), (200, 200), (480, 240), (540, 240), (575, 275),
            (616, 316), (960, 316), (2560, 316)
        ] {
            precondition(Geometry.sidebarWidth(in: total) == expected)
        }
        let landscape: CGFloat = 16.0 / 9
        typealias Video = VideoWindowGeometry
        precondition(Video.displayAspect(width: 1920, height: 1080, rotation: 0) == landscape)
        precondition(Video.displayAspect(width: 1920, height: 1080, rotation: 270) == 1 / landscape)
        precondition(Video.displayAspect(width: 1920, height: 1080, rotation: -90) == 1 / landscape)
        precondition(Video.displayAspect(width: 0, height: 1080, rotation: 90) == nil)
        precondition(Video.displayAspect(width: .infinity, height: 1080, rotation: 0) == nil)
        let docked = Video(screen: screen, sidebar: true, mini: false, aspect: landscape)
        let standard = docked.fitted(opened)
        precondition(standard.width == 1276 && standard.height == 540)
        precondition(standard.minX == opened.minX && standard.maxY == opened.maxY)
        let wider = docked.resized(CGSize(width: 1116, height: 540), from: standard.size)
        precondition(wider == CGSize(width: 1116, height: 450))
        let taller = docked.resized(CGSize(width: 1276, height: 600), from: standard.size)
        precondition(abs(taller.width - 316 - 600 * landscape) < 0.001)
        let reverse = docked.resized(CGSize(width: taller.width, height: 580), from: standard.size, current: taller)
        precondition(abs(reverse.height - 580) < 0.001)

        // Keep the height in charge even when AppKit repeats a request with
        // the old width, or reverses with a rounded current frame.
        let bottom = VideoResizeDrag(frame: standard, point: CGPoint(x: 610, y: 1))!
        let repeated = docked.resized(CGSize(width: standard.width, height: 600), from: standard.size,
                                      current: taller, drag: bottom)
        precondition(repeated == taller)
        let roundedCurrent = CGSize(width: taller.width.rounded(), height: taller.height)
        let back = docked.resized(CGSize(width: taller.width, height: 580), from: standard.size,
                                  current: roundedCurrent, drag: bottom)
        precondition(abs(back.height - 580) < 0.001 && abs(back.width - 316 - 580 * landscape) < 0.001)
        let anchored = docked.anchoredFrame(back, for: bottom)
        precondition(anchored.maxY == standard.maxY && abs(anchored.midX - standard.midX) < 0.001)

        let flat = Video(screen: screen, sidebar: false, mini: false, aspect: landscape)
        let baseline = CGRect(x: 300, y: 200, width: 800, height: 450)
        precondition(VideoResizeDrag(frame: baseline, point: CGPoint(x: 400, y: 40)) == nil)
        for x: CGFloat in [1, 488, 799] {
            for y: CGFloat in [1, 225, 449] {
                guard var drag = VideoResizeDrag(frame: baseline, point: CGPoint(x: x, y: y)) else { continue }
                drag.pointer.x += x < 400 ? 96 : -96
                drag.pointer.y += y < 225 ? 54 : -54
                let size = flat.resized(drag.proposed, from: baseline.size, drag: drag)
                let result = flat.anchoredFrame(size, for: drag)
                precondition(size == CGSize(width: 704, height: 396))
                if x == 1 { precondition(result.maxX == baseline.maxX) }
                if x == 799 { precondition(result.minX == baseline.minX) }
                if y == 1 { precondition(result.maxY == baseline.maxY) }
                if y == 449 { precondition(result.minY == baseline.minY) }
            }
        }
        let portrait = Video(screen: screen, sidebar: false, mini: false, aspect: 1 / landscape)
        let rounded = CGRect(x: 20, y: 70, width: 384, height: 683)
        precondition(portrait.fitted(rounded) == rounded)
        let portraitDrag = VideoResizeDrag(frame: rounded, point: CGPoint(x: 192, y: -2))!
        let shortened = portrait.resized(CGSize(width: 384, height: 640), from: rounded.size, drag: portraitDrag)
        precondition(shortened == CGSize(width: 360, height: 640))
        let vertical = portrait.fitted(original)
        precondition(vertical.minX == original.minX && vertical.maxY == original.maxY)
        precondition(vertical.minY == screen.minY && vertical.width < Geometry.minimumVideoWidth)
        let restored = flat.fitted(vertical, preferredLongEdge: original.width)
        precondition(restored == CGRect(x: original.minX, y: original.maxY - 540, width: 960, height: 540))
        precondition(Geometry.closing(Geometry.opening(vertical, in: screen), openedFrom: nil, expanded: nil,
                                      in: screen, minimumWidth: 0) == vertical)

        // Switching near the right and bottom edges must shrink the video,
        // not displace its top left. Include compact sidebars and negative origins.
        for display in [screen, second] {
            for sidebar in [true, false] {
                let anchor = CGPoint(x: display.maxX - (sidebar ? 575.5 : 372.5), y: display.minY + 469.5)
                var frame = CGRect(x: anchor.x, y: anchor.y - 360, width: sidebar ? 550 : 320, height: 360)
                for ratio: CGFloat in [landscape, 9.0 / 16, 2.35, 1, 4.0 / 3, landscape] {
                    let model = Video(screen: display, sidebar: sidebar, mini: false, aspect: ratio)
                    frame = model.fitted(frame, preferredLongEdge: 960)
                    precondition(frame.minX == anchor.x && frame.maxY == anchor.y)
                    precondition(display.insetBy(dx: -0.01, dy: -0.01).contains(frame))
                    precondition(abs(model.videoWidth(frame.width) / frame.height - ratio) < 0.001)
                }
            }
        }
        for bounds in [screen, second, compact, tiny] {
            for aspect: CGFloat in [landscape, 1 / landscape, 1, 2.35, 4 / 3, 0.4] {
                for sidebar in [false, true] {
                    let model = Video(screen: bounds, sidebar: sidebar, mini: false, aspect: aspect)
                    let frame = model.fitted(opened)
                    precondition(bounds.insetBy(dx: -0.01, dy: -0.01).contains(frame))
                    for input in [CGSize.zero, CGSize(width: 2800, height: 770), frame.size] {
                        let size = model.resized(input, from: frame.size)
                        precondition(size.width <= bounds.width && size.height <= bounds.height + 0.001)
                        precondition(abs(model.videoWidth(size.width) / size.height - aspect) < 0.001)
                    }
                }
            }
        }
        print("PlaylistGeometry tests passed")
    }
}
