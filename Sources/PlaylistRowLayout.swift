import CoreGraphics

/// All coordinates are measured from the top of a flipped table cell.
/// The same layout sets both the table row height and its content frames.
struct PlaylistRowLayout: Equatable {
    static let minimum: CGFloat = 80
    static let maximum: CGFloat = 282
    static let standard: CGFloat = 132

    let rowHeight: CGFloat
    let thumbnail: CGRect
    let title: CGRect
    let details: CGRect
    let directory: CGRect
    let playing: CGRect
    let stacked: Bool
    let splitDetails: Bool
    let titleLines: Int

    init(width: CGFloat, size: CGFloat, longName: Bool = false) {
        let inner = max(0, width - 18)
        let fraction = min(1, max(0, (size - Self.minimum) / (Self.maximum - Self.minimum)))
        let w = min(inner, (Self.minimum + fraction * (inner - Self.minimum)).rounded())
        let h = (w * 9 / 16).rounded()
        let remaining = inner - w - 10
        stacked = remaining < 93
        splitDetails = !stacked && remaining < 120 && h >= 62
        let directoryHeight: CGFloat = 16
        let directoryGap: CGFloat = 1
        if stacked {
            thumbnail = CGRect(x: round((width - w) / 2), y: 10, width: w, height: h)
            titleLines = 1
            title = CGRect(x: 10, y: h + 18, width: max(0, inner - 2), height: 19)
            details = CGRect(x: 10, y: h + 39, width: max(0, inner - 23), height: 17)
            playing = CGRect(x: width - 29, y: details.minY, width: 18, height: 17)
            rowHeight = h + 67 + directoryGap + directoryHeight
        } else {
            rowHeight = max(65, h + 20)
            thumbnail = CGRect(x: 9, y: round((rowHeight - h)/2), width: w, height: h)
            let x = thumbnail.maxX + 10
            let detailsHeight: CGFloat = splitDetails ? 33 : 17
            let gap: CGFloat = h >= 68 ? 4 : 2
            let infoHeight = gap + detailsHeight + directoryGap + directoryHeight
            titleLines = longName && rowHeight >= 36 + infoHeight + 10 ? 2 : 1
            let titleHeight: CGFloat = titleLines == 2 ? 36 : 19
            let y = floor((rowHeight - infoHeight - titleHeight) / 2)
            title = CGRect(x: x, y: y, width: remaining, height: titleHeight)
            details = CGRect(x: x, y: title.maxY + gap, width: remaining - 20, height: detailsHeight)
            playing = CGRect(x: width - 28, y: details.maxY - 17, width: 18, height: 17)
        }
        directory = CGRect(x: title.minX, y: details.maxY + directoryGap, width: title.width, height: directoryHeight)
    }
}
