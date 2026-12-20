import CoreGraphics

@main
struct TimelinePreviewLayoutTests {
    static func main() {
        func preview(_ w: CGFloat, _ h: CGFloat, anchor: CGFloat? = nil, width: CGFloat = 200,
                     text: CGFloat = 70, inset: CGFloat = 40, barY: CGFloat? = nil) -> CGRect {
            let video = CGRect(x: 0, y: 0, width: w, height: h)
            let bar = CGRect(x: 0, y: barY ?? min(29, (h * 0.049).rounded()), width: w, height: 78)
            let frame = TimelinePreviewLayout.fit(in: video, controls: bar, anchorX: anchor ?? w / 2,
                                                  width: width, timeWidth: text, topInset: inset)
            if frame.isEmpty { precondition(frame == .zero); return frame }
            precondition(frame.minX >= 8 && frame.maxX <= w - 8)
            precondition(frame.minY == bar.maxY + 6 && frame.maxY <= h - inset - 6)
            precondition(frame.midX == min(max(anchor ?? w / 2, 8 + frame.width / 2), w - 8 - frame.width / 2))
            if frame.height == 26 { precondition(frame.width == text) }
            else {
                precondition(frame.width <= width && frame.width >= text)
                precondition(frame.height == ((frame.width - 10) * 9 / 16).rounded() + 29)
            }
            return frame
        }

        let plain = preview(1647, 926)
        precondition(plain == CGRect(x: 723.5, y: 113, width: 200, height: 136))
        precondition(preview(1647, 926, anchor: 10).minX == 8)
        precondition(preview(1647, 926, anchor: 1647).maxX == 1639)
        precondition(preview(480, 270, width: 0).size == CGSize(width: 70, height: 26))
        precondition(preview(480, 130) == .zero && preview(70, 540) == .zero)
        precondition(preview(480, 270, anchor: .nan) == .zero)
        precondition(preview(480, 270, width: .infinity) == .zero)

        // Never flip below a raised bar, even when there is more space below.
        let raised = preview(960, 540, barY: 300)
        precondition(raised.height > 26 && raised.width < plain.width)
        precondition(preview(960, 540, barY: 384).height == 26)
        precondition(preview(960, 540, barY: 385) == .zero)
        precondition(preview(960, 540, width: 0, barY: 415) == .zero)

        // Sweep every user-selectable size across narrow, low and large
        // windows, including the upper drag limit and a long Shift label.
        for (w, h): (CGFloat, CGFloat) in [(1647, 926), (960, 540), (587, 330), (480, 270), (480, 210), (300, 534)] {
            let available = h - 78 - 8
            let highest = 8 + max(0, available - TimelinePreviewLayout.headroom(available: available))
            precondition(highest > 8)
            for width: CGFloat in [0, 150, 200, 280, 360] {
                for x: CGFloat in [0, w / 3, w / 2, w] {
                    for inset: CGFloat in [40, 47] {
                        for y: CGFloat in [8, (highest + 8) / 2, highest] {
                            let card = preview(w, h, anchor: x, width: width, text: 112, inset: inset, barY: y)
                            precondition(!card.isEmpty)
                            if width > 0 && h >= 330 { precondition(card.height > 26) }
                            if width == 0 { precondition(card.height == 26) }
                        }
                    }
                }
            }
        }
        print("Timeline preview layout passed (above slider, edge clamp, compact card and time-only fallback)")
    }
}
