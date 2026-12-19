import CoreGraphics

@main
struct PlaylistRowLayoutTests {
    private typealias Row = PlaylistRowLayout

    static func main() {
        checkBreakpoints()
        for width in 200...300 {
            checkSlider(width: CGFloat(width))
        }
        // Fractional cell widths and slider positions occur during live resizing.
        for width: CGFloat in [200.5, 225.25, 266.5, 284.75, 299.5] {
            checkSlider(width: width, step: 0.5)
        }
        print("PlaylistRowLayout tests passed")
    }

    private static func checkBreakpoints() {
        // At the full table width, slider points match thumbnail points.
        let compact = Row(width: 300, size: Row.minimum)
        precondition(compact.thumbnail.size == CGSize(width: 80, height: 45))
        precondition(compact.rowHeight == 65 && !compact.stacked)
        let standard = Row(width: 300, size: Row.standard, longName: true)
        precondition(standard.thumbnail.size == CGSize(width: 132, height: 74))
        precondition(standard.rowHeight == 94 && standard.titleLines == 2)
        let large = Row(width: 300, size: Row.maximum)
        precondition(large.thumbnail.size == CGSize(width: 282, height: 159))
        precondition(large.rowHeight == 243 && large.stacked)

        // With less horizontal space, metadata wraps first, then the whole row stacks.
        precondition(!Row(width: 300, size: 152).splitDetails)
        precondition(Row(width: 300, size: 153).splitDetails)
        precondition(!Row(width: 300, size: 179).stacked)
        precondition(Row(width: 300, size: 180).stacked)
        precondition(!Row(width: 201, size: 80).stacked)
        precondition(Row(width: 200, size: 80).stacked)

        // A second line must fit vertically for both metadata and long titles.
        precondition(!Row(width: 244, size: 120).splitDetails)
        precondition(Row(width: 244, size: 121).splitDetails)
        precondition(Row(width: 300, size: 109, longName: true).titleLines == 1)
        precondition(Row(width: 300, size: 110, longName: true).titleLines == 2)
        let tight = Row(width: 267, size: 153, longName: true)
        let roomy = Row(width: 267, size: 154, longName: true)
        precondition(tight.splitDetails && tight.titleLines == 1)
        precondition(roomy.splitDetails && roomy.titleLines == 2)
    }

    private static func checkSlider(width: CGFloat, step: CGFloat = 1) {
        let first = Row(width: width, size: 80)
        let last = Row(width: width, size: 282)
        precondition(Row(width: width, size: -10) == first)
        precondition(Row(width: width, size: 500) == last)
        precondition(first.thumbnail.width == 80)
        precondition(abs(last.thumbnail.width - (width - 18)) <= 0.5 && last.stacked)
        var previous = first
        for size in stride(from: CGFloat(80), through: 282, by: step) {
            let short = Row(width: width, size: size)
            let long = Row(width: width, size: size, longName: true)
            precondition(short.thumbnail.width >= previous.thumbnail.width)
            precondition(short.rowHeight >= previous.rowHeight)
            precondition(!previous.stacked || short.stacked)
            // Filenames may wrap, but their length must never change table geometry.
            precondition(short.titleLines == 1 && short.rowHeight == long.rowHeight)
            precondition(short.thumbnail == long.thumbnail && short.stacked == long.stacked)
            precondition(short.splitDetails == long.splitDetails)
            checkFrames(short, width: width, size: size)
            checkFrames(long, width: width, size: size)
            previous = short
        }
    }

    private static func checkFrames(_ row: Row, width: CGFloat, size: CGFloat) {
        let bounds = CGRect(x: 0, y: 0, width: width, height: row.rowHeight)
        let frames = [row.thumbnail, row.title, row.details, row.directory, row.playing]
        for (index, frame) in frames.enumerated() {
            precondition(!frame.isEmpty && bounds.contains(frame), "Outside row at \(width), \(size): \(row)")
            if width.rounded() == width { precondition(frame == frame.integral) }
            for other in frames.dropFirst(index + 1) {
                precondition(!frame.intersects(other), "Overlap at \(width), \(size): \(row)")
            }
        }
        precondition(abs(row.thumbnail.height - row.thumbnail.width * 9 / 16) <= 0.5)
        precondition(row.title.minX == row.details.minX && row.title.maxY < row.details.minY)
        precondition(row.title.height == (row.titleLines == 2 ? 36 : 19))
        precondition(row.details.height == (row.splitDetails ? 33 : 17))
        precondition(row.details.width >= 73 && row.details.maxX < row.playing.minX)
        precondition(row.directory.minX == row.title.minX && row.directory.width == row.title.width)
        precondition(row.details.maxY < row.directory.minY && row.directory.height == 16)
        precondition(row.directory.maxY <= bounds.maxY - 5)
        precondition(row.playing.maxY == row.details.maxY && row.playing.size == CGSize(width: 18, height: 17))
        if row.stacked {
            precondition(!row.splitDetails && row.titleLines == 1)
            precondition(abs(row.thumbnail.midX - bounds.midX) <= 0.5)
            precondition(row.thumbnail.maxY < row.title.minY && row.title.width >= 180)
        } else {
            precondition(row.thumbnail.maxX + 10 == row.title.minX && row.title.width >= 93)
            precondition(row.thumbnail.midY == bounds.midY)
            precondition(abs(row.title.union(row.directory).midY - bounds.midY) <= 0.5)
        }
    }
}
