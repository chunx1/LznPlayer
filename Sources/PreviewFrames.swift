import AppKit

/// Confine the decoder and all file-system checks to its serial worker.
private final class PreviewDecoder {
    private var reader: MotFrameReader?
    private var failedVersion: String?
    private var retryAfter = DispatchTime.now()

    func frame(_ url: URL, _ fraction: Double, exact: Bool, cancelled: () -> Bool) -> NSImage? {
        guard !cancelled(), let version = MotThumbnail.fileVersion(url) else { return nil }
        if reader?.fileVersion != version { reader = nil }
        // A hit avoids even opening a new decoder after the idle timeout.
        if let saved = MotFrameReader.cachedFrame(version: version, at: fraction, exact: exact) { return saved }
        if reader == nil {
            if version == failedVersion && DispatchTime.now() < retryAfter { return nil }
            reader = MotFrameReader(url: url, cancelled: cancelled)
            if reader == nil && !cancelled() {
                failedVersion = version
                retryAfter = .now() + .seconds(2)
            }
        }
        let image = reader?.frame(at: fraction, exact: exact, cancelled: cancelled)
        // A cancelled seek may still produce an event. Retiring this reader
        // prevents that event from satisfying another request.
        if cancelled() { reader = nil; return nil }
        return image
    }

    func releaseFile() { reader = nil }
}

/// At most one decode in progress and one replaceable target. The display
/// may advance while the pointer moves; a settled seek always wins.
final class PreviewSampler {
    private struct Request {
        let url: URL
        let fraction: Double
        let exact: Bool
        let show: (NSImage) -> Void
    }

    private let decoder = PreviewDecoder()
    private let queue = DispatchQueue(label: "LznPlayer.preview.pointer", qos: .userInitiated)
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
    private var running: Progress?
    private var pending: Request?
    private var delay: DispatchWorkItem?
    private var settle: DispatchWorkItem?
    private var release: DispatchWorkItem?
    private var nextSample = DispatchTime.now()
    private var file: URL?

    init() {
        pressure.setEventHandler { [weak self] in
            self?.end(immediate: true)
            MotFrameReader.discardCachedFrames()
        }
        pressure.activate()
    }

    func request(_ url: URL, fraction: Double, exact: Bool = false,
                 show: @escaping (NSImage) -> Void) {
        guard fraction.isFinite else { return }
        release?.cancel()
        settle?.cancel()
        if file != url {
            running?.cancel()
            nextSample = .now()
            file = url
        }
        pending = Request(url: url, fraction: fraction, exact: exact, show: show)
        pump()
        if !exact {
            let final = DispatchWorkItem { [weak self] in
                self?.request(url, fraction: fraction, exact: true, show: show)
            }
            settle = final
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: final)
        }
    }

    private func pump() {
        guard running == nil, let request = pending else { return }
        let now = DispatchTime.now()
        if !request.exact && now < nextSample {
            guard delay == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                self?.delay = nil
                self?.pump()
            }
            delay = work
            DispatchQueue.main.asyncAfter(deadline: nextSample, execute: work)
            return
        }
        delay?.cancel()
        delay = nil
        nextSample = now + .milliseconds(33)
        pending = nil
        let task = Progress(totalUnitCount: 1)
        running = task
        queue.async { [weak self, decoder] in
            let result = autoreleasepool {
                decoder.frame(request.url, request.fraction, exact: request.exact) { task.isCancelled }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.running = nil
                // Keep moving keyframes fluid, but never publish an old
                // settled frame after the user has picked a new position.
                let outdated = request.exact && self.pending != nil
                if !task.isCancelled, !outdated, self.file == request.url, self.pending?.exact != true, let result {
                    request.show(result)
                }
                self.pump()
            }
        }
    }

    func end(immediate: Bool = false) {
        running?.cancel()
        pending = nil
        delay?.cancel()
        delay = nil
        settle?.cancel()
        release?.cancel()
        file = nil
        let idle = DispatchWorkItem { [decoder] in decoder.releaseFile() }
        release = idle
        queue.asyncAfter(deadline: .now() + (immediate ? 0 : 1.5), execute: idle)
    }

    deinit {
        pressure.cancel()
        running?.cancel()
        queue.async { [decoder] in decoder.releaseFile() }
    }
}

/// Noninteractive overlay. Supplying nil for url keeps a compact time-only tip.
final class TimelinePreview: NSView {
    private let pane = GlassPane(radius: 12)
    private let still = NSImageView()
    private let time = playerLabel("", .monospacedDigitSystemFont(ofSize: 12, weight: .semibold))
    private let sampler = PreviewSampler()
    private var file: URL?
    private var position: Double?
    private var sampled: Double?
    private(set) var requestedWidth: CGFloat = 0
    var timeWidth: CGFloat { max(56, ceil(time.intrinsicContentSize.width) + 20) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        isHidden = true
        addSubview(pane)
        still.imageScaling = .scaleProportionallyUpOrDown
        still.wantsLayer = true
        still.layer?.masksToBounds = true
        still.layer?.cornerRadius = 8
        still.layer?.backgroundColor = NSColor.black.cgColor
        pane.body.addSubview(still)
        pane.body.addSubview(time)
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(url: URL?, fraction: Double, duration: Double, width: CGFloat,
              fine: Bool = false, fps: Double = 0) {
        guard duration.isFinite, duration > 0, fraction.isFinite else { hide(); return }
        let x = min(1, max(0, fraction))
        let next = url.flatMap { MediaLibrary.isVideo($0) && width > 0 ? $0 : nil }
        if next != file {
            if file != nil { sampler.end(immediate: true) }
            still.image = nil
            file = next
            sampled = nil
        }
        let seconds = ThumbnailSeekGesture.time(at: x, duration: duration, fps: fps)
        let label = (fine ? "⇧ 精调  " : "") + clockText(seconds)
        if label != time.stringValue { time.stringValue = label }
        requestedWidth = next == nil ? 0 : min(490, width)
        position = x
    }

    /// A resize can switch between a frame and a time tip without a new
    /// pointer event. Decode only when the fitted card can show an image.
    func place(in rect: NSRect) {
        guard position != nil else { return }
        isHidden = rect.isEmpty
        let tip = rect.height <= 26 || file == nil
        if still.isHidden != tip || frame != rect {
            frame = rect
            still.isHidden = tip
            needsLayout = true
        }
        guard !tip, let next = file, let x = position, sampled != x else { return }
        sampled = x
        sampler.request(next, fraction: x) { [weak self] image in self?.still.image = image }
    }

    func hide(immediate: Bool = false) {
        if immediate || file != nil { sampler.end(immediate: immediate) }
        isHidden = true
        file = nil
        position = nil
        sampled = nil
        still.image = nil
    }

    override func layout() {
        super.layout()
        pane.frame = bounds
        still.frame = NSRect(x: 5, y: 24, width: max(0, bounds.width - 10), height: max(0, bounds.height - 29))
        time.frame = NSRect(x: 4, y: still.isHidden ? 5 : 4, width: max(0, bounds.width - 8), height: 16)
    }
}
