import AppKit

/// Keep one utility decoder below the priority of interactive scrubbing.
/// Multiple cells requesting one file share a cancellable job.
final class PlaylistThumbnails {
    private final class Batch {
        let operation = BlockOperation()
        var callbacks: [UUID: (MotThumbnail?) -> Void] = [:]
    }

    private let cache = NSCache<NSString, MotThumbnail>()
    private let queue = OperationQueue()
    private var pending: [URL: Batch] = [:]
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)

    init() {
        cache.countLimit = 80
        cache.totalCostLimit = 32 * 1024 * 1024
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        queue.name = "LznPlayer.playlist.posters"
        pressure.setEventHandler { [weak self] in self?.cache.removeAllObjects() }
        pressure.activate()
    }

    func request(_ file: URL, owner: ScrubThumbnail? = nil, then completion: @escaping (MotThumbnail?) -> Void) {
        let existing = pending[file]
        let batch = existing ?? Batch()
        let id = UUID()
        batch.callbacks[id] = completion
        owner?.cancelPoster = { [weak self, weak batch] in
            guard let self, let batch else { return }
            batch.callbacks[id] = nil
            // A same-turn table reload may immediately reuse this request.
            DispatchQueue.main.async { [weak self, weak batch] in
                guard let self, let batch, batch.callbacks.isEmpty, self.pending[file] === batch else { return }
                self.pending[file] = nil
                batch.operation.cancel()
            }
        }
        guard existing == nil else { return }
        pending[file] = batch
        let operation = batch.operation
        operation.addExecutionBlock { [weak self, weak operation, cache] in
            guard let operation else { return }
            let result: MotThumbnail? = autoreleasepool {
                guard !operation.isCancelled, let version = MotThumbnail.fileVersion(file) else { return nil }
                if let saved = cache.object(forKey: version as NSString) { return saved }
                let value = MotThumbnail.read(file) { operation.isCancelled }
                guard !operation.isCancelled, let value, MotThumbnail.fileVersion(file) == version else { return nil }
                cache.setObject(value, forKey: version as NSString, cost: value.image == nil ? 128 : 480 * 270 * 4)
                return value
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, let batch = self.pending[file], batch.operation === operation else { return }
                self.pending[file] = nil
                batch.callbacks.values.forEach { $0(result) }
            }
        }
        queue.addOperation(operation)
    }

    func cancelRequests() {
        queue.cancelAllOperations()
        pending.removeAll()
    }

    func discardAll() {
        cancelRequests()
        cache.removeAllObjects()
    }

    deinit {
        pressure.cancel()
        queue.cancelAllOperations()
    }
}

/// Share a single decoder and modifier-key monitor across recycled table rows.
final class FrameScrubber {
    private let sampler = PreviewSampler()
    private weak var owner: ScrubThumbnail?
    private var flags: Any?

    func request(_ thumbnail: ScrubThumbnail, url: URL, fraction: Double, exact: Bool) {
        if owner !== thumbnail {
            owner?.restore()
            owner = thumbnail
        }
        if flags == nil {
            flags = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.owner?.shiftChanged(event.modifierFlags.contains(.shift))
                return event
            }
        }
        sampler.request(url, fraction: fraction, exact: exact) { [weak self, weak thumbnail] image in
            guard let thumbnail, self?.owner === thumbnail, thumbnail.url == url else { return }
            thumbnail.showFrame(image)
        }
    }

    func leave(_ thumbnail: ScrubThumbnail) {
        if owner === thumbnail { end() }
    }

    func end(immediate: Bool = false) {
        if let flags { NSEvent.removeMonitor(flags); self.flags = nil }
        sampler.end(immediate: immediate)
        owner?.restore()
        owner = nil
    }

    deinit { if let flags { NSEvent.removeMonitor(flags) } }
}

/// Hovering and dragging sample the isolated decoder. Only a click on the
/// lower progress rail commits the selected fraction to the main player.
final class ScrubThumbnail: NSView {
    private let image = NSImageView()
    private let timestamp = playerLabel("", .monospacedDigitSystemFont(ofSize: 10, weight: .semibold), color: .white)
    private let rail = NSView()
    private let fill = NSView()
    private let handle = NSView()
    private var tracking: NSTrackingArea?
    private var poster: NSImage?
    private var position: Double?
    private var pointer: Double?
    private var fine = ThumbnailFineSeek()
    private var duration: Double = 0
    private var frameRate: Double = 0
    var onSeek: ((URL, Double) -> Void)?
    var onImageClick: ((URL, Int) -> Void)?
    fileprivate var cancelPoster: (() -> Void)? {
        didSet { oldValue?() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { cancelPoster = nil }
    }

    deinit { cancelPoster?() }
    private var seekGesture = ThumbnailSeekGesture()
    private var dragging = false
    private weak var scrubber: FrameScrubber?
    private(set) var url: URL?
    var interactive: Bool { !isHidden && url != nil && scrubber != nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.20).cgColor
        image.symbolConfiguration = .init(pointSize: 18, weight: .medium)
        addSubview(image)
        for part in [timestamp, rail, fill, handle] {
            part.wantsLayer = true
            part.isHidden = true
            addSubview(part)
        }
        timestamp.layer?.cornerRadius = 4
        timestamp.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.74).cgColor
        rail.layer?.cornerRadius = 1.5
        rail.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.68).cgColor
        fill.layer?.cornerRadius = 1.5
        fill.layer?.backgroundColor = NSColor.systemBlue.cgColor
        handle.layer?.cornerRadius = 4
        handle.layer?.backgroundColor = NSColor.white.cgColor
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ file: URL, scrubber: FrameScrubber) {
        cancelPoster = nil
        self.scrubber?.leave(self)
        self.scrubber = scrubber
        let video = MediaLibrary.isVideo(file)
        url = video ? file : nil
        duration = 0
        frameRate = 0
        poster = nil
        restore()
        setAccessibilityLabel(video ? "单击选中，双击播放，拖动预览，按住 Shift 精细定位，点击底部进度条跳转" : "音频")
        window?.invalidateCursorRects(for: self)
    }
    func apply(_ result: MotThumbnail) {
        duration = result.duration
        frameRate = result.frameRate
        poster = result.image
        if let pointer, NSEvent.modifierFlags.contains(.shift) {
            sample(pointer, shift: true, exact: true)
        } else if let position { updateTime(position) }
        else { restore() }
    }
    func showFrame(_ frame: NSImage) {
        image.imageScaling = .scaleProportionallyUpOrDown
        image.image = frame
    }
    func restore() {
        seekGesture.cancel()
        dragging = false
        position = nil
        pointer = nil
        fine = ThumbnailFineSeek()
        if let poster { showFrame(poster) }
        else {
            image.imageScaling = .scaleNone
            image.image = NSImage(systemSymbolName: url == nil ? "music.note" : "film", accessibilityDescription: nil)
        }
        for part in [timestamp, rail, fill, handle] { part.isHidden = true }
    }
    private func updateTime(_ fraction: Double) {
        let seconds = ThumbnailSeekGesture.time(at: fraction, duration: duration, fps: frameRate)
        let label = duration > 0 ? clockText(seconds) : "\(Int(fraction * 100))%"
        timestamp.stringValue = fine.anchor == nil ? label : "⇧ " + label
        fill.layer?.backgroundColor = (fine.anchor == nil ? NSColor.systemBlue : .systemOrange).cgColor
        timestamp.isHidden = false
        for part in [rail, fill, handle] { part.isHidden = false }
        needsLayout = true
    }
    override func layout() {
        super.layout()
        image.frame = bounds
        let width = max(1, bounds.width - 16)
        let x = round((pointer ?? 0) * width)
        rail.frame = NSRect(x: 8, y: 6, width: width, height: 3)
        fill.frame = NSRect(x: 8, y: 6, width: x, height: 3)
        handle.frame = NSRect(x: 4+x, y: 3.5, width: 8, height: 8)
        let tagWidth = min(max(0, bounds.width - 8), ceil(timestamp.intrinsicContentSize.width) + 9)
        timestamp.frame = NSRect(x: bounds.width - tagWidth - 5, y: 14, width: tagWidth, height: 16)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved,
              .activeInKeyWindow, .inVisibleRect, .enabledDuringMouseDrag], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func resetCursorRects() {
        guard interactive else { return }
        let (strip, image) = bounds.divided(atDistance: 15, from: .minYEdge)
        addCursorRect(strip, cursor: .pointingHand)
        addCursorRect(image, cursor: .resizeLeftRight)
    }
    override func mouseEntered(with event: NSEvent) { if NSEvent.pressedMouseButtons == 0 { sample(event) } }
    override func mouseMoved(with event: NSEvent) { sample(event) }
    override func mouseExited(with event: NSEvent) { if !dragging { scrubber?.leave(self) } }
    override func mouseDown(with event: NSEvent) {
        guard interactive else { return }
        dragging = true
        seekGesture.begin(at: convert(event.locationInWindow, from: nil), in: bounds)
        sample(event)
    }
    override func mouseDragged(with event: NSEvent) {
        guard dragging else { return }
        seekGesture.move(to: convert(event.locationInWindow, from: nil))
        sample(event)
    }
    override func mouseUp(with event: NSEvent) {
        guard dragging else { return }
        dragging = false
        sample(event, exact: true)
        let point = convert(event.locationInWindow, from: nil)
        let click = seekGesture.finish(at: point, in: bounds)
        guard let url, !isHiddenOrHasHiddenAncestor else { return }
        switch click {
        case .rail:
            if let position { onSeek?(url, position) }
        case .image:
            onImageClick?(url, event.clickCount)
        case nil:
            if !bounds.contains(point) { scrubber?.leave(self) }
        }
    }
    func shiftChanged(_ enabled: Bool) {
        guard let pointer, enabled != (fine.anchor != nil) else { return }
        sample(pointer, shift: enabled, exact: true)
    }

    private func sample(_ event: NSEvent, exact: Bool = false) {
        let point = convert(event.locationInWindow, from: nil)
        sample(ThumbnailSeekGesture.fraction(at: point, in: bounds),
               shift: event.modifierFlags.contains(.shift), exact: exact)
    }

    private func sample(_ raw: Double, shift: Bool, exact: Bool) {
        guard let url, let scrubber, !isHiddenOrHasHiddenAncestor else { return }
        let fraction = fine.fraction(raw, duration: duration, shift: shift)
        guard exact || position != fraction || pointer != raw else { return }
        pointer = raw
        position = fraction
        updateTime(fraction)
        scrubber.request(self, url: url, fraction: fraction, exact: exact)
    }
}
