import AppKit
import UniformTypeIdentifiers

final class PlayerController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let ui = PlayerSurface(frame: NSRect(x: 0, y: 0, width: 960, height: 560))
    var engine: MotVideoView { ui.engine }
    var bar: Controls { ui.controls }
    var window: PlayerWindow!
    let defaults = UserDefaults.standard
    let library = MediaLibrary()
    let markerStore = MarkerStore()
    var markerExport: Task<Void, Never>?
    var markerExportSource: URL?
    var terminationPending = false
    var videoRotation: VideoRotation?
    var rotationSaves: Set<URL> = []
    var chooseMarkerFolder: (URL, String, NSWindow, @escaping (URL?) -> Void) -> Void = { directory, message, window, reply in
        let panel = NSOpenPanel()
        panel.title = "导出标记片段"
        panel.prompt = "导出"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = directory
        panel.message = message
        panel.beginSheetModal(for: window) { reply($0 == .OK ? panel.url : nil) }
    }
    var jumps = SeekHistory()
    let bindings = InputBindings(defaults: .standard)
    lazy var aboutPanel = AboutPanel()
    var openFeedbackPage: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    lazy var preferences = PreferencesController(defaults: defaults, bindings: bindings) { [weak self] _ in
        self?.refreshShortcuts()
        self?.refreshMenuBindings()
    }
    var advanced: AdvancedPanel?
    var miniState: NormalWindowState?
    var stopTimer: Timer?
    var captureTimer: Timer?
    var shuffle = ShuffleQueue()
    var active: URL?
    var performanceMonitor = PerformanceMonitor()
    var packetBudget: PacketBudget?
    var memoryConstrained = false
    private var pressureSource: DispatchSourceMemoryPressure?
    var loaded = false
    var paused = true
    var ended = false
    var duration = 0.0
    var time = 0.0
    var volume = 80.0
    var muted = false
    var speed = 1.0
    var loopStart: Double?
    var loopEnd: Double?
    var seekStep: Int { defaults.integer(forKey: "seekStep") }
    var fullScreen: Bool { window.styleMask.contains(.fullScreen) }
    var extraSubs: [URL] = []
    var ready = false
    var lastGesture: TimeInterval = 0
    var wheelAccumulator: CGFloat = 0
    var pinchAccumulator: CGFloat = 0
    var scrollingHorizontally = false
    var pacing = SeekPacing()
    var settleTimer: Timer?
    private let fileScans = DispatchQueue(label: "LznPlayer.fileScans", qos: .userInitiated)
    private var scanGeneration = UUID()
    var replacementPending = false
    private var pendingPreviewSeek: (fraction: Double, paused: Bool)?
    private var startPaused = CommandLine.arguments.contains("--start-paused")
    private var queuedFiles: [URL] = []
    var videoWindowSizing = VideoWindowSizing()
    var tabs: [VideoTab] = []
    var selectedTab = 0
    private var restoringTab = false
    var transitioningFullscreen = false
    private var heartbeat: Timer?
    private var lastSave = Date()
    var isShowingPopup = false
    private var hideAt = Date.distantFuture
    private var subtitleInset: Int?
    private var sleepToken: NSObjectProtocol?
    private var didLaunch = false
    private var isQuitting = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: ["volume":80.0, "seekStep":5, "volumeStep":5,
                                    "autoNext":true, "resume":true, "remember":true,
                                    "clickPause":false, "naturalWheel":false, "wheelSeek":false,
                                    "preview.width":200, "playlist.persist":true, "similarOnly":false])
        defaults.register(defaults: SubtitleOptions.defaults)
        defaults.register(defaults: AdvancedMedia.defaults)
        volume = min(100, max(0, defaults.double(forKey: "volume")))
        window = PlayerWindow(contentRect: ui.frame, styleMask: [.titled, .closable, .miniaturizable,
                                .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        AdvancedPanel.register(sections: advancedSections(), defaults: defaults)
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.title = playerName
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.contentMinSize = NSSize(width: 480, height: 330)
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = ui
        window.backgroundColor = .black
        window.acceptsMouseMovedEvents = true
        window.delegate = self
        window.center()
        if let saved = defaults.string(forKey: "videoWindowFrame") {
            let frame = NSRectFromString(saved)
            if frame.width >= 300, frame.height >= 210,
               NSScreen.screens.contains(where: { $0.visibleFrame.intersection(frame).width > 200 }) {
                window.contentMinSize = NSSize(width: min(frame.width, PlaylistGeometry.minimumVideoWidth),
                                               height: min(frame.height, 330))
                window.setFrame(frame, display: false)
            }
        } else {
            // Keep the legacy frame key for existing installations.
            window.setFrameUsingName("MotPlayerMain")
        }
        window.keyHandler = { [weak self] in self?.handleKey($0) ?? false }
        window.flagsChanged = { [weak self] in self?.bar.seek.modifiersChanged($0) }
        window.pointerMoved = { [weak self] point in
            guard let self else { return }
            let seek = self.bar.seek
            if seek.pointerFraction != nil && !seek.dragging && !seek.bounds.contains(seek.convert(point, from: nil)) {
                seek.resetHover()
            }
            if self.ui.videoBounds.contains(self.ui.convert(point, from: nil)) { self.reveal() }
        }
        applyWindowStyle()
        installMenus()
        connectUI()
        updateRecent()
        engine.eventHandler = { [weak self] in self?.event($0, $1) }
        ready = engine.start()
        if ready {
            setVolume(volume, show: false)
            applyMediaSettings()
            let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
            pressure.setEventHandler { [weak self] in
                guard let self, let event = self.pressureSource?.data, !self.isQuitting else { return }
                self.memoryConstrained = !event.intersection([.warning, .critical]).isEmpty
                self.applyPacketBudget()
            }
            pressureSource = pressure
            pressure.resume()
        }
        refreshShortcuts()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(ui)
        NSApp.activate(ignoringOtherApps: true)
        didLaunch = true
        if !ready { ui.show("播放引擎初始化失败，请检查本地组件", seconds: 10) }
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.04
        RunLoop.main.add(timer, forMode: .common)
        heartbeat = timer
        if CommandLine.arguments.contains("--show-playlist") { togglePlaylist() }
        if !queuedFiles.isEmpty {
            open(queuedFiles)
            queuedFiles = []
        } else if ready, library.restorePlaylist() {
            if defaults.bool(forKey: "playlist.wasOpen"), ui.sidebar.isHidden { togglePlaylist() }
            ui.playlist.refresh(library)
            guard let current = library.current else {
                if ui.sidebar.isHidden { togglePlaylist() }
                return
            }
            if FileManager.default.isReadableFile(atPath: current.path) {
                // Normal launches restore the last frame silently. An explicit
                // open still follows the existing autoplay behaviour.
                if !CommandLine.arguments.contains("--restore-last") { startPaused = true }
                loadCurrent()
            } else {
                if ui.sidebar.isHidden { togglePlaylist() }
                ui.show("上次的文件暂不可用，已保留播放列表", seconds: 4)
            }
        } else if CommandLine.arguments.contains("--restore-last"), let last = recentFiles.first {
            open([last])
        }
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        if didLaunch {
            window.makeKeyAndOrderFront(nil)
            open(urls)
        } else { queuedFiles += urls }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        finishVideoRotation()
        guard markerExport != nil || !rotationSaves.isEmpty else { return .terminateNow }
        terminationPending = true
        markerExport?.cancel()
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        isQuitting = true
        savePosition()
        resetSeeking()
        pressureSource?.cancel()
        pressureSource = nil
        cancelBurst()
        stopTimer?.invalidate()
        saveVideoFrame()
        if library.persistsQueue && !library.items.isEmpty {
            defaults.set(miniState?.sidebar ?? !ui.sidebar.isHidden, forKey: "playlist.wasOpen")
        }
        bar.seek.resetHover()
        ui.playlist.setOpen(false)
        heartbeat?.invalidate()
        preventSleep(false)
        engine.eventHandler = nil
        engine.shutdown()
    }

    private func preventSleep(_ prevent: Bool) {
        if prevent && sleepToken == nil {
            sleepToken = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled],
                                                                reason: "正在播放视频")
        } else if !prevent, let token = sleepToken {
            ProcessInfo.processInfo.endActivity(token)
            sleepToken = nil
        }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        saveVideoFrame()
        transitioningFullscreen = true
    }
    func windowDidEnterFullScreen(_ notification: Notification) {
        transitioningFullscreen = false
        setFullScreenIcon()
        refreshAdvanced()
        reveal()
    }
    func windowWillExitFullScreen(_ notification: Notification) { transitioningFullscreen = true }
    func windowDidExitFullScreen(_ notification: Notification) {
        transitioningFullscreen = false
        applyWindowStyle()
        resizeForSidebar()
        setFullScreenIcon()
        refreshAdvanced()
        reveal()
    }
    func windowDidBecomeKey(_ notification: Notification) { reveal() }
    func windowDidResignKey(_ notification: Notification) {
        ui.playlist.endPreview()
        ui.playlist.trashPopup.dismiss()
        bar.markerPopup.dismiss()
        bar.endRepositioning()
        bar.seek.resetHover()
    }
    func windowWillClose(_ notification: Notification) {
        ui.playlist.trashPopup.dismiss()
        finishVideoRotation()
        saveVideoFrame()
        NSApp.windows.first { $0.windowController is PreferencesController }?.close()
        advanced?.close()
    }
    private func saveVideoFrame() {
        guard !fullScreen, !transitioningFullscreen, let screen = window.screen else { return }
        let frame = savedVideoFrame(in: screen.visibleFrame)
        defaults.set(NSStringFromRect(frame), forKey: "videoWindowFrame")
    }
    func setFullScreenIcon() {
        bar.fullscreen.setIcon(fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                               hint(fullScreen ? "退出全屏" : "进入全屏", .fullScreen))
    }
    func toggleFullScreen() {
        guard !transitioningFullscreen else { return }
        if miniState != nil { toggleMiniPlayer() }
        if !fullScreen && defaults.bool(forKey: "window.borderless") {
            let frame = window.frame
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.setFrame(frame, display: true)
        }
        window.toggleFullScreen(nil)
    }
    func togglePlaylist() {
        if miniState != nil {
            toggleMiniPlayer()
            if !ui.sidebar.isHidden { return }
        }
        let show = ui.sidebar.isHidden
        ui.sidebar.isHidden = !show
        bar.list.highlightedAction = show
        ui.needsLayout = true
        resizeForSidebar()
        ui.layoutSubtreeIfNeeded()
        if show { ui.playlist.refresh(library) }
        ui.playlist.setOpen(show)
        window.makeFirstResponder(ui)
        reveal()
    }

    func reveal() {
        hideAt = Date().addingTimeInterval(2.25)
        guard ui.playingFile || !tabs.isEmpty else { return }
        ui.showTabs(!tabs.isEmpty)
        guard ui.playingFile else { return }
        if !ui.controlsVisible {
            ui.displayControls(true)
            updateTime()
            setTrafficLights(hidden: false)
            placeSubtitles()
        }
    }
    // A raised bar can leave room for subtitles at their own position.
    // Reserve two text lines plus the player's normal bottom margin.
    func placeSubtitles() {
        guard loaded, !ui.audioOnly else { return }
        let h = max(1, ui.playbackBounds.height)
        let frame = miniState == nil ? bar.frame : ui.mini.frame
        let preferred = defaults.integer(forKey: "subtitle.offset")
        let twoLines = (2 * defaults.double(forKey: "subtitle.size") + 22) / 720
        let fitsBelow = frame.minY >= h * (CGFloat(preferred) / 100 + twoLines) + 6
        let inset = !ui.controlsVisible || fitsBelow ? 0 : Int(ceil((frame.maxY + 4) / h * 100))
        let offset = min(90, min(inset, 37) + preferred)
        guard offset != subtitleInset else { return }
        engine.setString("sub-pos", value: String(100 - offset))
        subtitleInset = offset
    }
    private func setTrafficLights(hidden: Bool) {
        for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(type)?.isHidden = hidden
        }
    }
    var hideRecent: Bool { defaults.bool(forKey: "privacy.hideRecent") || library.isPrivateSession }
    var recentFiles: [URL] { hideRecent ? [] : library.recent }
    func updateRecent() {
        ui.welcome.recent.isHidden = recentFiles.isEmpty
        ui.welcome.needsLayout = true
    }
    private func tick() {
        guard loaded else { return }
        let now = Date()
        let isPaused = engine.getString("pause") == "yes"
        if isPaused != paused {
            paused = isPaused
            updatePlayIcon()
            if paused { reveal() }
        }
        preventSleep(!paused && !ui.audioOnly)
        if now >= hideAt && !isShowingPopup && window.attachedSheet == nil && !bar.seek.dragging && !bar.isRepositioning {
            ui.showTabs(false)
        }
        if !paused && !ui.audioOnly && ui.controlsVisible && !isShowingPopup && now >= hideAt
            && !bar.seek.dragging && !bar.volume.dragging && !bar.isRepositioning && window.attachedSheet == nil {
            let mouse = ui.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            let overControls = (miniState == nil ? bar.frame : ui.mini.frame).insetBy(dx: -6, dy: -6).contains(mouse)
            let overMarker = !bar.markerPopup.isHidden && bar.markerPopup.frame.contains(mouse)
            if (!overControls && !overMarker && mouse.y < ui.bounds.height - 40) || !ui.bounds.contains(mouse) {
                ui.displayControls(false)
                setTrafficLights(hidden: true)
                ui.hover(nil, duration: duration)
                if window.isKeyWindow && ui.videoBounds.contains(mouse) { NSCursor.setHiddenUntilMouseMoves(true) }
            }
        }
        placeSubtitles()
        if duration <= 0 {
            duration = number("duration")
            if duration > 0 { loadMarkers() }
        }
        if !bar.seek.dragging && settleTimer == nil {
            time = number("time-pos", fallback: time)
            if !bar.isHidden { updateTime() }
        }
        if !paused, !ended, !bar.seek.dragging, settleTimer == nil, loopEnd == nil, time > 0,
           trim.outro > 0, time >= duration - trim.outro {
            finishPlayback(skipped: true)
            return
        }
        if now.timeIntervalSince(lastSave) > 5 { savePosition(); lastSave = now }
        refreshInfo()
    }

    func choose(adding: Bool = false, subtitles: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = !subtitles
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = subtitles ? "载入字幕" : adding ? "添加" : "打开"
        if subtitles {
            panel.allowedContentTypes = ["srt","ass","ssa","vtt","sub","smi","idx","sup","lrc","ttml","sami"]
                .compactMap { UTType(filenameExtension: $0) }
        }
        panel.beginSheetModal(for: window) { [weak self] result in
            if result == .OK { self?.open(panel.urls, adding: adding) }
        }
    }
    func handleDrop(_ files: [URL], target: DropTarget) {
        if target == .play { startPaused = false }
        open(files, adding: target == .append)
    }

    // Directory scans finish asynchronously. Never publish a result in a
    // different privacy session or resurrect a cleared/replaced queue.
    func invalidateFileScans() {
        scanGeneration = UUID()
        replacementPending = false
    }

    func addFolderVideos(for file: URL) {
        guard ready, file.isFileURL, library.items.contains(file) else { return }
        let request = scanGeneration
        let directory = file.deletingLastPathComponent()
        fileScans.async { [weak self] in
            let result = Result { try MediaLibrary.videos(in: directory) }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isQuitting, self.scanGeneration == request,
                      self.library.items.contains(file) else { return }
                guard case .success(let videos) = result else {
                    self.ui.show("无法读取目录，请检查磁盘连接和访问权限", seconds: 3)
                    return
                }
                guard !videos.isEmpty else { self.ui.show("当前目录没有可添加的视频"); return }
                let before = self.library.items.count
                self.library.append(videos, selectFirst: false)
                let count = self.library.items.count - before
                guard count > 0 else { self.ui.show("该目录的视频已全部在播放列表中"); return }
                self.ui.playlist.endSearch()
                self.ui.playlist.refresh(self.library)
                self.refreshAdvanced()
                self.ui.show("已添加 \(count) 个视频到播放列表")
            }
        }
    }

    func open(_ urls: [URL], adding: Bool = false) {
        guard ready, !urls.isEmpty else { return }
        let subtitles = urls.filter(MediaLibrary.isSubtitle)
        if subtitles.count == urls.count {
            if loaded {
                for subtitle in subtitles where addSubtitle(subtitle) {
                    // When returning from another video mpv has to reopen any
                    // manually attached subtitle. Keep it in this tab only.
                    if tabs.indices.contains(selectedTab), !tabs[selectedTab].subtitles.contains(subtitle) {
                        tabs[selectedTab].subtitles.append(subtitle)
                    }
                }
            }
            else { ui.show("请先打开视频") }
            return
        }
        // Consecutive appends must preserve drop order even when scanning a folder.
        if !adding {
            invalidateFileScans()
            replacementPending = true
        }
        let request = scanGeneration
        let neighbors = !adding && defaults.bool(forKey: "siblings") && urls.count == 1 && MediaLibrary.isMedia(urls[0])
        let similarOnly = defaults.bool(forKey: "similarOnly")
        fileScans.async { [weak self] in
            let chosen = MediaLibrary.expand(urls)
            let siblings = neighbors && !chosen.isEmpty
                ? (similarOnly ? MediaLibrary.similarSiblings(of: chosen[0]) : MediaLibrary.siblings(of: chosen[0])) : []
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isQuitting, self.scanGeneration == request else { return }
                if !adding {
                    guard self.replacementPending else { return }
                    self.replacementPending = false
                }
                guard let first = chosen.first else { self.ui.show("没有找到可播放的本地文件", seconds: 3); return }
                self.library.beginManualOpen()
                self.ui.playlist.endSearch()
                if adding {
                    let before = self.library.items.count
                    self.library.append(chosen, selectFirst: false)
                    self.showSidebar(markers: false)
                    let count = self.library.items.count - before
                    self.ui.show(count == 0 ? "文件已在播放列表中" : "已添加 \(count) 个文件")
                    self.ui.playlist.refresh(self.library)
                    self.refreshAdvanced()
                } else {
                    self.jumps.clear()
                    self.shuffle = ShuffleQueue()
                    // Keep one shared list while another tab still depends on it.
                    let queue = siblings.contains(first) ? siblings : chosen
                    if self.tabs.count > 1 && (!self.library.containsPrivateItems || self.library.isPrivateSession) {
                        self.library.append(queue)
                        if let index = self.library.items.firstIndex(of: first) { self.library.select(index) }
                    } else {
                        self.resetTabs()
                        self.library.replace(queue, selecting: first)
                    }
                    self.loadCurrent(subtitles: subtitles)
                }
            }
        }
    }

    func seekFromPlaylist(_ file: URL, fraction: Double, undoPaused: Bool? = nil) {
        guard fraction.isFinite, let index = library.items.firstIndex(of: file) else { return }
        // Selecting another time supersedes a pending replacement, not additions.
        replacementPending = false
        if undoPaused == nil { rememberJump() }
        if file == active {
            if loaded {
                applyPreviewSeek(fraction)
                if let undoPaused { pause(undoPaused) }
            } else { pendingPreviewSeek = (fraction, undoPaused ?? paused) }
        } else {
            library.select(index)
            loadCurrent(previewFraction: fraction, undoPaused: undoPaused)
        }
    }

    private func applyPreviewSeek(_ fraction: Double) {
        duration = number("duration", fallback: duration)
        guard duration > 0 else { ui.show("无法定位此视频"); return }
        let target = ThumbnailSeekGesture.time(at: fraction, duration: duration, fps: number("container-fps"))
        seek(to: target)
        reveal()
        ui.show("定位到  " + clockText(target), seconds: 0.9)
    }

    func loadCurrent(subtitles: [URL] = [], previewFraction: Double? = nil, undoPaused: Bool? = nil,
                     restoringTab restore: Bool = false) {
        guard !terminationPending else { return }
        guard let url = library.current else { stop(); return }
        savePosition()
        finishVideoRotation()
        cancelBurst()
        resetSeeking()
        bar.seek.cancelTracking()
        pendingPreviewSeek = previewFraction.map { ($0, undoPaused ?? (active != nil && paused)) }
        extraSubs = subtitles
        clearLoop(silent: true)
        loaded = false
        resetVideoSizing()
        performanceMonitor.reset()
        restoringTab = restore
        if !restore { setTabFile(url, subtitles: subtitles) }
        active = url
        loadMarkers()
        ended = false
        time = 0
        duration = 0
        updateTime()
        paused = restore || (pendingPreviewSeek?.paused ?? startPaused)
        refreshTabs()
        ui.audioOnly = false
        ui.playingFile = true
        subtitleInset = nil
        setTrafficLights(hidden: false)
        setRepresentedFile()
        ui.playlist.refresh(library)
        updatePlayIcon()
        reveal()
        if rotationSaves.contains(url) {
            engine.command(["stop"])
            ui.show("正在保存旋转…")
            return
        }
        startLoadingVideo(url)
    }

    func startLoadingVideo(_ url: URL) {
        videoRotation = VideoRotation(file: url)
        // A new file must not start playing from zero while a requested
        // thumbnail position is waiting for its duration to become available.
        engine.setString("pause", value: paused || pendingPreviewSeek != nil ? "yes" : "no")
        prepareMediaFile()
        if !engine.command(["loadfile", url.path, "replace"]) {
            failed()
            return
        }
    }
    func playPlaylistItem(_ index: Int) {
        guard library.items.indices.contains(index) else { return }
        replacementPending = false
        startPaused = false
        if loaded, library.items[index] == active {
            if paused || ended { togglePlay() }
        } else {
            playIndex(index)
        }
    }
    func playIndex(_ index: Int, automatic: Bool = false) {
        guard library.items.indices.contains(index) else { return }
        if !automatic { replacementPending = false }
        if !automatic, library.items[index] != active { rememberJump() }
        library.select(index)
        loadCurrent()
    }
    @discardableResult
    func adjacent(_ step: Int, automatic: Bool = false) -> Bool {
        let index = defaults.bool(forKey: "playback.shuffle")
            ? shuffle.adjacent(step, items: library.items, current: library.current, wrap: repeatMode == .list)
            : library.adjacent(step, wrap: repeatMode == .list)
        if let index { playIndex(index, automatic: automatic); return true }
        if !automatic { ui.show(step < 0 ? "已是第一项" : "已是最后一项") }
        return false
    }
    func stop() {
        if miniState != nil { toggleMiniPlayer() }
        savePosition()
        finishVideoRotation()
        snapshotTab()
        resetSeeking()
        bar.seek.cancelTracking()
        cancelBurst()
        invalidateFileScans()
        pendingPreviewSeek = nil
        startPaused = false
        extraSubs.removeAll()
        clearLoop(silent: true)
        loaded = false
        resetVideoSizing(stopped: true)
        restoringTab = false
        performanceMonitor.reset()
        ended = false
        active = nil
        loadMarkers()
        paused = true
        engine.command(["stop"])
        window.title = playerName
        window.representedURL = nil
        if tabs.count <= 1 { resetTabs() }
        ui.playingFile = false
        refreshTabs()
        ui.showTabs(!tabs.isEmpty)
        ui.audioOnly = false
        ui.displayControls(false)
        preventSleep(false)
        setTrafficLights(hidden: false)
        updateRecent()
        ui.playlist.refresh(library)
        refreshAdvanced()
    }
    func failed() {
        let file = active?.lastPathComponent ?? "文件"
        stop()
        ui.show("无法播放「\(file)」", seconds: 4)
    }
    func event(_ event: String, _ message: String?) {
        guard let active, !isQuitting, !terminationPending, !rotationSaves.contains(active) else { return }
        switch event {
        case "file-loaded":
            guard engine.getString("path") == active.path else { return }
            loaded = true
            let keepPaused = startPaused
            startPaused = false
            duration = number("duration")
            ended = false
            ui.audioOnly = number("vid") <= 0
            updateRotationButton()
            loadMarkers()
            if ui.audioOnly && miniState != nil { toggleMiniPlayer() }
            let remember = defaults.bool(forKey: "remember")
            if remember { library.remember(active) }
            let restore = restoringTab
            restoringTab = false
            if let request = pendingPreviewSeek {
                pendingPreviewSeek = nil
                applyPreviewSeek(request.fraction)
                pause(request.paused)
            } else if restore {
                restoreTabPlayback()
            } else {
                if remember, defaults.bool(forKey: "resume"),
                   let last = library.resumePosition(for: active), last < duration {
                    seek(to: last)
                    ui.show("从 \(clockText(last)) 继续播放")
                } else if trim.intro > 0 {
                    seek(to: trim.intro)
                }
                // keep-open can pause the old stream again between loadfile
                // and file-loaded. Apply the intended state to the new stream.
                pause(keepPaused)
            }
            if ui.audioOnly { ui.song.stringValue = active.deletingPathExtension().lastPathComponent }
            mediaFileLoaded()
            updateVideoSizing()
            for subtitle in extraSubs { addSubtitle(subtitle) }
            extraSubs = []
            refreshTabs()
            refreshAdvanced()
            reveal()
            tick()
        case "video-reconfig" where loaded && !ui.audioOnly:
            // Some codecs expose transfer characteristics and size only after
            // their first decoded frame, or change them mid-stream.
            applyOutputSettings()
            updateVideoSizing()
        case "end-file" where message == "eof", "eof-reached":
            finishPlayback()
        case "playback-restart":
            if engine.getString("eof-reached") == "no" { ended = false }
            if loaded && !ui.audioOnly { updateVideoSizing() }
        case "error":
            if !loaded { failed() }
        default: break
        }
    }
    func savePosition() {
        guard loaded, let active, defaults.bool(forKey: "remember"), !bar.seek.dragging else { return }
        // During coalesced keyboard jumps the displayed target is newer than
        // the last frame returned by mpv, even if we immediately change files.
        library.savePosition(ended ? 0 : currentPosition, duration: duration, for: active)
    }
    var currentPosition: Double {
        let pending = settleTimer != nil || engine.getString("seeking") == "yes"
        return pending ? time : number("time-pos", fallback: time)
    }
    func number(_ name: String, fallback: Double = 0) -> Double {
        let value = engine.getDouble(name)
        return value.isFinite ? value : fallback
    }
    func updateTime() {
        let elapsed = clockText(time)
        let total = clockText(duration)
        if bar.elapsed.stringValue.count != elapsed.count || bar.total.stringValue.count != total.count { bar.needsLayout = true }
        if bar.elapsed.stringValue != elapsed { bar.elapsed.stringValue = elapsed }
        if bar.total.stringValue != total { bar.total.stringValue = total }
        // loadCurrent resets the duration to zero before every file, including
        // files of the same length. Avoid polling mpv for FPS on every tick.
        if bar.seek.mediaDuration != duration {
            bar.seek.mediaDuration = duration
            bar.seek.mediaFPS = duration > 0 && !ui.audioOnly ? number("container-fps") : 0
        }
        bar.seek.active = duration > 0
        let end = ThumbnailSeekGesture.time(at: 1, duration: duration, fps: bar.seek.mediaFPS)
        bar.seek.fraction = duration <= 0 || time <= 0 ? 0 : (time >= end ? 1 : time / duration)
    }
    func updatePlayIcon() {
        ui.mini.play.setIcon(paused ? "play.fill" : "pause.fill", hint(paused ? "播放" : "暂停", .playPause))
        bar.play.setIcon(paused ? "play.fill" : "pause.fill", hint(paused ? "播放" : "暂停", .playPause))
    }
}
