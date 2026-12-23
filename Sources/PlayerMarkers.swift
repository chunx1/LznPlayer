import AppKit

extension PlayerController {
    private var markers: MarkerPanel { ui.playlist.markers }
    private var hasMarkerSource: Bool {
        loaded && !ui.audioOnly && active?.isFileURL == true && duration.isFinite && duration > 0
    }
    var markingEnabled: Bool {
        defaults.object(forKey: "marker.enabled") as? Bool ?? true
    }
    var canMarkClip: Bool { markingEnabled && hasMarkerSource }
    private var markerColor: MarkerColor {
        markerStore.timeline.pending?.color ?? MarkerColor(rawValue: defaults.string(forKey: "marker.color") ?? "") ?? .red
    }

    func showSidebar(markers: Bool) {
        if miniState != nil { toggleMiniPlayer() }
        ui.playlist.showMarkers(markers)
        if ui.sidebar.isHidden { togglePlaylist() }
    }

    func toggleSidebarTab(markers: Bool) {
        if !ui.sidebar.isHidden && ui.playlist.showingMarkers == markers { togglePlaylist() }
        else { showSidebar(markers: markers) }
    }

    func connectMarkers() {
        bar.markerSwitch.target = self
        bar.markerSwitch.action = #selector(markerSwitchChanged(_:))
        bar.marker.run = { [weak self] _ in self?.markClip() }
        markers.onAdd = { [weak self] in self?.markClip() }
        markers.onChoose = { [weak self] in self?.chooseMarkerColor($0) }
        markers.onSeek = { [weak self] time in
            guard let self, self.hasMarkerSource else { return }
            self.rememberJump()
            self.seek(to: time)
            self.reveal()
        }
        markers.onChange = { [weak self] point in
            guard let self, self.markerStore.timeline.points.contains(where: { $0.id == point.id }) else { return }
            self.saveMarker(point)
        }
        markers.onDelete = { [weak self] in self?.removeMarker($0) }
        markers.onExport = { [weak self] in self?.chooseMarkerDestination(for: $0) }
        markers.onCancel = { [weak self] in self?.markerExport?.cancel() }
        markers.onFolder = { [weak self] in
            guard let self, let file = self.markerStore.file else { return }
            let folder = self.markers.exportDirectory ?? MarkerOutput.folder(for: file)
            if let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]),
               values.isDirectory == true, values.isSymbolicLink != true, values.isPackage != true {
                if !NSWorkspace.shared.open(folder) { self.ui.show("无法打开导出文件夹") }
            } else { self.revealInFinder(file) }
        }
        loadMarkers()
    }

    @objc private func markerSwitchChanged(_ sender: NSSwitch) {
        setMarkingEnabled(sender.state == .on)
    }

    func setMarkingEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "marker.enabled")
        updateMarkerButton()
        updateMarkerOverlay()
        reveal()
        let note = markerStore.timeline.pending.map { " · 起点 " + MarkerTime.text($0.time) } ?? ""
        ui.show(enabled ? "片段标记已开启" + note : "片段标记已关闭，已有标记保留", seconds: 1.5)
    }

    func loadMarkers() {
        // The switch controls capture and the overlay, never the user's saved clips.
        markerStore.load(hasMarkerSource ? active : nil, duration: hasMarkerSource ? duration : 0,
                         temporary: library.isPrivateSession || library.containsPrivateItems)
        refreshMarkers()
    }

    private func refreshMarkers(focus: UUID? = nil) {
        updateMarkerButton()
        markers.update(file: markerStore.file, timeline: markerStore.timeline, color: markerColor,
                       temporary: markerStore.isTemporary, focus: focus)
        updateMarkerOverlay()
    }

    private func updateMarkerOverlay() {
        let timeline = markerStore.timeline
        let length = timeline.duration
        var dots: [(Double, MarkerColor)] = []
        var ranges: [(Double, Double, MarkerColor)] = []
        if markingEnabled && length > 0 {
            for mark in timeline.points {
                dots.append((mark.time / length, mark.color))
                if let end = mark.end {
                    dots.append((end / length, mark.color))
                    ranges.append((mark.time / length, end / length, mark.color))
                }
            }
        }
        bar.seek.markers = dots
        bar.seek.markedRanges = ranges
    }

    func updateMarkerButton() {
        let enabled = markingEnabled
        let state: NSControl.StateValue = enabled ? .on : .off
        if bar.markerSwitch.state != state { bar.markerSwitch.state = state }
        bar.markerSwitch.toolTip = enabled ? "关闭片段标记，隐藏进度条上的彩点和区间线" : "开启片段标记，显示进度条上的彩点和区间线"
        ui.playlist.setMarkingEnabled(enabled)
        bar.marker.isEnabled = canMarkClip
        bar.marker.setAccessibilityHelp(enabled ? "点击标记，悬停显示开关，右键选择颜色" : "悬停显示开关，或在视频菜单中启用片段标记")
        guard enabled else {
            bar.marker.setIcon("bookmark", "片段标记已关闭，悬停显示开关")
            bar.marker.iconTint = .secondaryLabelColor
            bar.marker.menu = nil
            return
        }
        let pending = markerStore.timeline.pending
        let color = markerColor
        bar.markerColor = color
        let action = hint(pending == nil ? "标记起点" : "标记结束", .markClip)
        let tip = "\(action) · \(color.title) · 右键选择颜色"
        bar.marker.setIcon(pending == nil ? "bookmark.fill" : "stop.circle.fill", tip)
        bar.marker.setAccessibilityLabel(tip)
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let pending {
            menu.markerItem("取消起点  \(MarkerTime.text(pending.time))", symbol: "xmark.circle") {
                [weak self] in self?.cancelMarkerStart()
            }
            menu.addItem(.separator())
        }
        menu.markerItem(pending == nil ? "新标记颜色" : "当前片段颜色", enabled: false) {}
        menu.markerColors(selected: color) { [weak self] in self?.chooseMarkerColor($0) }
        menu.addItem(.separator())
        menu.markerItem(hint("查看标记", .markers), symbol: "sidebar.right") {
            [weak self] in self?.showSidebar(markers: true)
        }
        bar.marker.menu = menu
    }

    func markClip() {
        guard markingEnabled else { ui.show("请悬停在书签上，打开片段标记"); return }
        guard hasMarkerSource, let active else { ui.show("请先打开可定位的视频"); return }
        if markerStore.file != active.standardizedFileURL || markerStore.timeline.duration != duration { loadMarkers() }
        let atEnd = ended && engine.getString("eof-reached") == "yes"
        let seconds = atEnd ? duration : min(duration, max(0, currentPosition))
        let color = markerColor
        do {
            var point: ClipMarker?
            try markerStore.update { point = try $0.mark(at: seconds, color: color) }
            guard let point else { return }
            refreshMarkers(focus: point.id)
            reveal()
            if let length = point.length {
                showSidebar(markers: true)
                ui.show("标记结束  ·  " + String(format: "%.2f 秒", length), seconds: 1.9)
            } else {
                ui.show("标记起点  ·  \(MarkerTime.text(seconds))", seconds: 1.7)
            }
        } catch {
            let pending = markerStore.timeline.pending != nil
            ui.show(pending ? "请移到起点之后再标记结束" : error.localizedDescription, seconds: 2.5)
        }
    }

    func cancelMarkerStart() {
        guard let point = markerStore.timeline.pending else { return }
        removeMarker(point.id)
    }

    private func chooseMarkerColor(_ color: MarkerColor) {
        if var pending = markerStore.timeline.pending {
            pending.color = color
            saveMarker(pending)
        } else {
            defaults.set(color.rawValue, forKey: "marker.color")
            refreshMarkers()
        }
    }

    private func saveMarker(_ point: ClipMarker) {
        do {
            try markerStore.update { try $0.save(point) }
            refreshMarkers(focus: point.id)
        } catch { ui.show(error.localizedDescription, seconds: 2.5) }
    }

    private func removeMarker(_ id: UUID) {
        let pending = markerStore.timeline.pending?.id == id
        do {
            try markerStore.update { $0.remove(id) }
            refreshMarkers()
            ui.show(pending ? "已取消标记起点" : "已删除标记，已导出的文件保留")
        } catch { ui.show(error.localizedDescription, seconds: 2.5) }
    }

    private func chooseMarkerDestination(for points: [ClipMarker]) {
        guard markerExport == nil, window.attachedSheet == nil, let source = markerStore.file,
              !points.isEmpty, points.allSatisfy({ $0.end != nil && markerStore.timeline.points.contains($0) }) else { return }
        // Use an immutable selection if playback advances while the sheet is open.
        let folder = try? MarkerOutput.prepareDefault(for: source)
        let message = (folder == nil ? "无法使用默认「标记」文件夹，请另选可写位置。\n" : "") +
            "将导出 \(points.count) 个 MP4 片段，每个片段使用对应的访达标签。"
        chooseMarkerFolder(folder ?? source.deletingLastPathComponent(), message, window) { [weak self] picked in
            guard let self, let picked, self.markerExport == nil else { return }
            self.startExport(points, from: source, to: picked)
        }
    }

    private func startExport(_ points: [ClipMarker], from source: URL, to directory: URL) {
        markers.exporting(0, message: "正在准备 \(points.count) 个片段")
        markerExportSource = source
        markerExport = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.markerExport = nil
                self.markerExportSource = nil
                self.markers.exporting(nil)
                self.finishTerminationIfReady()
            }
            var saved = 0, untagged = 0
            do {
                for (i, point) in points.enumerated() {
                    try Task.checkCancellation()
                    let output = try await MarkerOutput.write(point, from: source, to: directory) { [weak self] fraction in
                        let total = (Double(i) + fraction) / Double(points.count)
                        self?.markers.exporting(total, message: "正在导出 \(i+1) / \(points.count)  ·  \(Int(100*total))%")
                    }
                    saved += 1
                    if !output.tagged { untagged += 1 }
                    if self.markerStore.file == source { self.markers.exportDirectory = directory }
                }
                let note = untagged == 0 ? "" : "，\(untagged) 个文件未能写入颜色标签"
                self.ui.show("已导出 \(saved) 个片段" + note, seconds: untagged == 0 ? 3 : 6)
            } catch {
                let reason = Task.isCancelled ? "已取消导出" : "导出失败 · \(error.localizedDescription)"
                self.ui.show(reason + (saved == 0 ? "" : "，已保留 \(saved) 个片段"), seconds: 5)
            }
        }
    }
}
