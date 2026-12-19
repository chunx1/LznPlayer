import CoreGraphics

enum TimelinePreviewLayout {
    /// AppKit coordinates. A 26-point frame is a time-only tip. No frame is
    /// returned when even that would cover the controls or another overlay.
    static func fit(in video: CGRect, controls: CGRect, anchorX: CGFloat, width: CGFloat,
                    timeWidth: CGFloat, topInset: CGFloat, captions: [CGRect], obstacles: [CGRect]) -> CGRect {
        let gap: CGFloat = 6
        let bottom = video.minY + gap
        let top = video.maxY - max(topInset, 0) - gap
        let above = max(bottom, controls.maxY + gap)
        let below = min(top, controls.minY - gap)
        let left = video.minX + 8, right = video.maxX - 8
        guard !video.isEmpty, !video.isInfinite,
              [left, right, bottom, top, above, below, anchorX, topInset, width, timeWidth].allSatisfy(\.isFinite),
              width >= 0, timeWidth > 0, right - left >= timeWidth, top - bottom >= 26 else { return .zero }

        let area = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
        let blocks = (captions + obstacles).filter { !$0.isEmpty }
            .map { $0.insetBy(dx: -gap, dy: -gap).intersection(area) }
            .filter { !$0.isEmpty }.sorted { $0.minX < $1.minX }
        let anchor = max(left, min(right, anchorX))
        let preferred = min(width, area.width)
        let minimum = max(timeWidth, min(preferred, 80))
        var image: CGRect = .zero, tip: CGRect = .zero
        var imageCost = CGFloat.infinity, tipCost = CGFloat.infinity

        func consider(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, _ ceiling: CGFloat, underneath: Bool) {
            guard x1 - x0 >= timeWidth, ceiling - y >= 26 else { return }
            // A preview can slide beside a caption or info panel, but it
            // should stay over the pointer. Edge clamping is always allowed.
            let reach = min(108, max(36, preferred / 2))
            let near = min(x0 > left ? anchor - x0 : .infinity, x1 < right ? x1 - anchor : .infinity)
            guard near >= -12 else { return }
            let capacity = min(x1 - x0, (near + reach) * 2)
            func candidate(_ w: CGFloat, _ h: CGFloat) -> (CGRect, CGFloat) {
                let ideal = min(max(anchor - w / 2, left), right - w)
                let x = min(max(ideal, x0), x1 - w)
                // Anchor the edge facing the controls. A shorter card below
                // the bar should rise with it instead of staying at the bottom.
                let rect = CGRect(x: x, y: underneath ? ceiling - h : y, width: w, height: h)
                let lift = underneath ? below - ceiling : y - above
                let distance = lift + 2 * abs(x - ideal)
                return (rect, distance)
            }
            let (label, cost) = candidate(timeWidth, 26)
            if cost < tipCost { tip = label; tipCost = cost }

            // The image height rounds to the nearest point. Pick the
            // largest whole width strictly below the next half-point.
            let available = floor(ceiling - y) - 29
            let limit = ceil((available + 0.5) * 16 / 9 + 10) - 1
            let w = min(preferred, capacity, limit)
            guard w >= minimum else { return }
            let (card, distance) = candidate(w, ((w - 10) * 9 / 16).rounded() + 29)
            let score = distance + 1.5 * (preferred - w)
            if score < imageCost { image = card; imageCost = score }
        }

        // An optimal card rests on the controls or on an obstruction. Scan
        // the horizontal gaps within each possible vertical span on one side.
        func scan(from low: CGFloat, to high: CGFloat, underneath: Bool) {
            guard high - low >= 26 else { return }
            let ceilings = [high] + blocks.map(\.minY).filter { $0 < high }
            for y in [low] + blocks.map(\.maxY) where y >= low && y + 26 <= high {
                for ceiling in ceilings where ceiling >= y + 26 {
                    var x = left
                    for block in blocks where block.maxY > y && block.minY < ceiling {
                        if block.minX > x { consider(x, block.minX, y, ceiling, underneath: underneath) }
                        x = max(x, block.maxX)
                    }
                    consider(x, right, y, ceiling, underneath: underneath)
                }
            }
        }
        // Above wins ties. Keep the narrow strip under a low bar free, but
        // still allow the lower side in a short window with a top-docked bar.
        scan(from: above, to: top, underneath: false)
        if imageCost > 0, width > 0 || tipCost > 0,
           below - bottom >= min(controls.height, top - above) {
            scan(from: bottom, to: below, underneath: true)
        }
        return image.isEmpty ? tip : image
    }
}
