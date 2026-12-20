import AppKit

private final class MarkerCommand: NSMenuItem {
    var run: (() -> Void)?
    @objc func performCommand() { run?() }
}

extension NSMenu {
    @discardableResult
    func markerItem(_ title: String, symbol: String? = nil, color: MarkerColor? = nil,
                    selected: Bool = false, enabled: Bool = true, run: @escaping () -> Void) -> NSMenuItem {
        let item = MarkerCommand(title: title, action: #selector(MarkerCommand.performCommand), keyEquivalent: "")
        item.run = run
        item.target = item
        item.isEnabled = enabled
        item.state = selected ? .on : .off
        if let color { item.image = color.dot() }
        else if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        addItem(item)
        return item
    }

    func markerColors(selected: MarkerColor?, choose: @escaping (MarkerColor) -> Void) {
        for color in MarkerColor.allCases {
            markerItem(color.title, color: color, selected: color == selected) { choose(color) }
        }
    }
}

extension MarkerColor {
    func dot(selected: Bool = false) -> NSImage {
        let tint = color
        return NSImage(size: NSSize(width: 20, height: 20), flipped: false) { rect in
            tint.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 3.5, dy: 3.5)).fill()
            if selected {
                tint.setStroke()
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 0.8, dy: 0.8))
                ring.lineWidth = 1.6
                ring.stroke()
            }
            return true
        }
    }
}

final class MarkerTable: NSTableView {
    var menuForRow: ((Int) -> NSMenu?)?
    override func menu(for event: NSEvent) -> NSMenu? {
        menuForRow?(row(at: convert(event.locationInWindow, from: nil)))
    }
}

final class MarkerSelection: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.controlAccentColor.withAlphaComponent(0.19).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 2), xRadius: 10, yRadius: 10).fill()
    }
}

/// Requests are generated only for visible rows. A reused cell cannot display
/// a frame that belonged to a different file or an earlier edit.
final class MarkerRow: NSTableCellView {
    let more = ActionButton("ellipsis.circle", "编辑或导出这个片段", size: 15)
    let swatch = NSButton()
    private let picture = NSImageView()
    private let caption = playerLabel("", .systemFont(ofSize: 13, weight: .semibold))
    private let start = playerLabel("", .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium))
    private let end = playerLabel("", .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular), color: .secondaryLabelColor)
    private var task: BlockOperation?
    var chooseColor: ((NSButton) -> Void)?
    var rowMenu: (() -> NSMenu?)?
    override var isFlipped: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        for field in [caption, start, end] {
            field.alignment = .left
            field.lineBreakMode = .byTruncatingTail
        }
        picture.wantsLayer = true
        picture.layer?.cornerRadius = 6
        picture.layer?.masksToBounds = true
        picture.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        picture.imageScaling = .scaleProportionallyUpOrDown
        swatch.title = ""
        swatch.isBordered = false
        swatch.imagePosition = .imageOnly
        swatch.target = self
        swatch.action = #selector(pick)
        more.run = { [weak self] button in
            self?.rowMenu?()?.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
        }
        [picture, swatch, caption, start, end, more].forEach(addSubview)
    }

    required init?(coder: NSCoder) { nil }
    @objc private func pick() { chooseColor?(swatch) }
    override func menu(for event: NSEvent) -> NSMenu? { rowMenu?() }

    func configure(_ mark: ClipMarker, source: URL, duration: Double, queue: OperationQueue) {
        let pending = mark.end == nil
        let seconds = mark.length.map { String(format: "%.2f 秒", $0) } ?? "待标记结束"
        caption.stringValue = mark.title.isEmpty ? seconds : mark.title
        start.stringValue = "始  " + MarkerTime.text(mark.time)
        end.stringValue = mark.end.map { "终  " + MarkerTime.text($0) } ?? "再点一次结束"
        end.textColor = pending ? .controlAccentColor : .secondaryLabelColor
        swatch.image = mark.color.dot()
        swatch.toolTip = mark.color.title + " · 更改此标记的颜色"
        swatch.setAccessibilityLabel(swatch.toolTip)
        let label = [mark.color.title, caption.stringValue, start.stringValue, end.stringValue].joined(separator: "，")
        setAccessibilityLabel(label)
        toolTip = label + "。单击回到起点，双击编辑"
        task?.cancel()
        picture.image = nil
        guard duration > 0 else { return }
        let f = mark.time / duration
        let job = BlockOperation()
        job.addExecutionBlock { [weak job, weak self] in
            guard let job, !job.isCancelled, let version = MotThumbnail.fileVersion(source) else { return }
            let result = MotFrameReader.cachedFrame(version: version, at: f, exact: true)
                ?? MotFrameReader(url: source, cancelled: { job.isCancelled })?.frame(at: f, exact: true, cancelled: { job.isCancelled })
            DispatchQueue.main.async { [weak self] in
                guard let self, self.task === job, !job.isCancelled else { return }
                self.picture.image = result
            }
        }
        task = job
        queue.addOperation(job)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        task = nil
        picture.image = nil
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let imageWidth = min(95, max(42, w - 181))
        let h = min(59, max(36, imageWidth * 9 / 16))
        picture.frame = NSRect(x: 9, y: (bounds.height - h) / 2, width: imageWidth, height: h)
        let x = picture.frame.maxX + 8
        swatch.frame = NSRect(x: x - 3, y: 7, width: 22, height: 22)
        more.frame = NSRect(x: w - 32, y: 6, width: 26, height: 26)
        caption.frame = NSRect(x: x + 19, y: 9, width: max(0, w - x - 50), height: 19)
        start.frame = NSRect(x: x, y: 31, width: max(0, w - x - 4), height: 17)
        end.frame = NSRect(x: x, y: 51, width: max(0, w - x - 4), height: 17)
    }
}
