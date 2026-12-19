import CoreGraphics

@main
struct TimelinePreviewLayoutTests {
    static func main() {
        func preview(_ w: CGFloat, _ h: CGFloat, anchor: CGFloat? = nil, width: CGFloat = 200,
                     text: CGFloat = 70, inset: CGFloat = 40, captions: [CGRect] = [], obstacles: [CGRect] = [],
                     barY: CGFloat? = nil) -> CGRect {
            let video = CGRect(x: 0, y: 0, width: w, height: h)
            let bar = CGRect(x: 0, y: barY ?? min(29, (h * 0.049).rounded()), width: w, height: 78)
            let frame = TimelinePreviewLayout.fit(in: video, controls: bar, anchorX: anchor ?? w / 2,
                                                  width: width, timeWidth: text, topInset: inset,
                                                  captions: captions, obstacles: obstacles)
            if frame.isEmpty { precondition(frame == .zero); return frame }
            precondition(frame.minX >= 8 && frame.maxX <= w - 8)
            precondition(frame.minY >= 6 && frame.maxY <= h - inset - 6)
            precondition(frame.minY >= bar.maxY + 6 || (barY != nil && frame.maxY <= bar.minY - 6))
            for item in captions + obstacles where !item.isEmpty {
                precondition(!frame.intersects(item.insetBy(dx: -5.99, dy: -5.99)))
            }
            if frame.height == 26 { precondition(frame.width == text) }
            else {
                precondition(frame.width <= width && frame.width >= text)
                precondition(frame.height == ((frame.width - 10) * 9 / 16).rounded() + 29)
            }
            return frame
        }

        let plain = preview(1647, 926)
        precondition(plain == CGRect(x: 723.5, y: 113, width: 200, height: 136))
        let captions = [CGRect(x: 210, y: 122, width: 1220, height: 77)]
        let above = preview(1647, 926, captions: captions)
        precondition(above.minY == 205 && above.size == plain.size && above.midX == plain.midX)
        let upper = CGRect(x: 200, y: 237, width: 1270, height: 65)
        let below = preview(1647, 926, captions: [upper])
        precondition(below.minY == plain.minY && below.maxY <= upper.minY - 6 && below.width > 150)
        let twoTracks = preview(1647, 926, captions: captions + [CGRect(x: 0, y: 760, width: 1647, height: 63)])
        precondition(twoTracks == above)
        precondition(preview(1647, 926, anchor: 10, captions: captions).minX == 8)
        precondition(preview(1647, 926, anchor: 1647).maxX == 1639)

        let info = CGRect(x: 18, y: 110, width: 356, height: 295)
        let moved = preview(960, 540, anchor: 440, obstacles: [info])
        precondition(moved.minX == 380 && moved.minY == 110 && moved.width == 200)
        let smallCaption = CGRect(x: 92, y: 106, width: 296, height: 34)
        let small = preview(480, 270, captions: [smallCaption])
        precondition(small.minY == 146 && small.height > 26 && small.width < 200)
        precondition(preview(480, 270, width: 360, captions: [smallCaption]) == small)
        let tip = preview(480, 210, captions: [CGRect(x: 0, y: 85, width: 480, height: 26)])
        precondition(tip.height == 26 && tip.minY == 117)
        precondition(preview(480, 270, width: 0).size == CGSize(width: 70, height: 26))
        precondition(preview(480, 270, obstacles: [CGRect(x: 0, y: 0, width: 480, height: 270)]) == .zero)
        precondition(preview(480, 130) == .zero && preview(70, 540) == .zero)
        precondition(preview(480, 270, anchor: .nan) == .zero)

        // Both sides fit in the middle. Prefer the usual side unless a
        // caption or a narrow gap would force the preview away or shrink it.
        precondition(preview(960, 540, barY: 200).minY == 284)
        let rowAbove = CGRect(x: 0, y: 285, width: 960, height: 58)
        let underBar = preview(960, 540, captions: [rowAbove], barY: 200)
        precondition(underBar.size == plain.size && underBar.maxY == 194)
        let moreSpaceBelow = preview(960, 540, barY: 300)
        precondition(moreSpaceBelow.size == plain.size && moreSpaceBelow.maxY == 294)
        precondition(preview(960, 540, width: 0, barY: 415).maxY == 409)
        let rowBelow = CGRect(x: 0, y: 349, width: 960, height: 47)
        let underRow = preview(960, 540, captions: [rowBelow], barY: 410)
        precondition(underRow.maxY == 343 && underRow.size == plain.size)
        let beside = preview(960, 540, anchor: 440, obstacles: [info], barY: 410)
        precondition(beside.minX == 380 && beside.maxY == 404 && beside.size == plain.size)
        let short = preview(480, 210, barY: 86)
        precondition(short.maxY == 80 && short.height > 26 && short.width < 200)
        let shortTip = preview(480, 176, barY: 52)
        precondition(shortTip.maxY == 46 && shortTip.height == 26)
        let lowRow = CGRect(x: 0, y: 130, width: 960, height: 50)
        precondition(preview(960, 540, width: 0, captions: [lowRow], barY: 46).minY == 186)

        // Reuse a requested width throughout a resize, including a narrow
        // portrait window and compact heights with a top tab strip.
        for (w, h): (CGFloat, CGFloat) in [(1647, 926), (960, 540), (587, 330), (480, 270), (480, 210), (300, 534)] {
            for width: CGFloat in [0, 150, 200, 280, 360] {
                for x in [0, w / 3, w / 2, w] {
                    let row = CGRect(x: w / 6, y: 105.5, width: w * 2 / 3, height: h * 0.085)
                    let card = preview(w, h, anchor: x, width: width, captions: [row])
                    precondition(!card.isEmpty)
                    _ = preview(w, h, anchor: x, width: width, text: 112, captions: [row], obstacles: [info])
                    for barY in [(h - 78) / 2, h - 126] {
                        _ = preview(w, h, anchor: x, width: width, captions: [row], obstacles: [info], barY: barY)
                    }
                }
            }
        }
        print("Timeline preview layout passed (movable controls, captions, panels, tabs, resize, time-only fallback)")
    }
}
