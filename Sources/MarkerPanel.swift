import AppKit

final class MarkerPanel: NSView, NSTableViewDataSource, NSTableViewDelegate {
    var onAdd: (() -> Void)?
    var onChoose: ((MarkerColor) -> Void)?
    var onSeek: ((Double) -> Void)?
    var onChange: ((ClipMarker) -> Void)?
    var onDelete: ((UUID) -> Void)?
    var onExport: (([ClipMarker]) -> Void)?
    var onCancel: (() -> Void)?
    var onFolder: (() -> Void)?
    var count: Int { points.count }
    private var points: [ClipMarker] = []
    private var displayed: [ClipMarker] { filter.map { color in points.filter { $0.color == color } } ?? points }
    private var rows: [ClipMarker] = []
    private var source: URL?
    private var duration: Double = 0
    private var temporary = false
    private var filter: MarkerColor?
    private var visible = false
    var markingEnabled = true {
        didSet {
            guard markingEnabled != oldValue else { return }
            colorTitle.isHidden = !markingEnabled
            for dot in dots { dot.isHidden = !markingEnabled }
            updateActions()
            needsLayout = true
        }
    }
    private var selected: UUID?
    private var revealAfterLayout = false
    private var busy = false
    private var progressText = ""
    var exportDirectory: URL? { didSet { updateActions() } }
    private let queue = OperationQueue()
    private let colorTitle = playerLabel("新标记", .systemFont(ofSize: 12, weight: .medium), color: .secondaryLabelColor)
    private(set) var dots: [NSButton] = []
    private let scroll = NSScrollView()
    let table = MarkerTable()
    private let divider = NSBox()
    private let empty = playerLabel("", .systemFont(ofSize: 14, weight: .semibold))
    private let hint = playerLabel("", .systemFont(ofSize: 12), color: .secondaryLabelColor)
    let export = NSButton(title: "导出…", target: nil, action: nil)
    let all = NSButton(title: "导出全部…", target: nil, action: nil)
    let folder = ActionButton("folder", "在访达中查看导出位置", size: 14)
    private let info = playerLabel("", .systemFont(ofSize: 11.5), color: .secondaryLabelColor)
    private let instruction = playerLabel("", .systemFont(ofSize: 11.5, weight: .medium), color: .secondaryLabelColor)
    private let filterReset = NSButton(title: "全部", target: nil, action: nil)
    private let stopButton = NSButton(title: "取消导出", target: nil, action: nil)
    private let progress = NSProgressIndicator()
    override var isFlipped: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        queue.maxConcurrentOperationCount = 1
        queue.name = "LznPlayer.markerFrames"
        queue.qualityOfService = .utility
        for (index, color) in MarkerColor.allCases.enumerated() {
            let button = NSButton()
            button.isBordered = false
            button.title = ""
            button.image = color.dot()
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(pick(_:))
            button.tag = index
            button.toolTip = color.title
            button.setAccessibilityLabel(color.title)
            addSubview(button)
            dots.append(button)
        }
        let column = NSTableColumn(identifier: .init("clips"))
        column.resizingMask = .autoresizingMask
        column.minWidth = 1
        table.addTableColumn(column)
        table.style = .plain
        table.headerView = nil
        table.rowHeight = 76
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.focusRingType = .none
        table.autoresizingMask = .width
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(jump)
        table.doubleAction = #selector(editClicked)
        table.menuForRow = { [weak self] i in
            guard let self, self.rows.indices.contains(i) else { return nil }
            return self.menu(self.rows[i])
        }
        table.setAccessibilityLabel("当前影片的标记")
        table.setAccessibilityHelp("单击回到起点，双击编辑，右键更改颜色或导出")
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        divider.boxType = .separator
        export.bezelColor = .controlAccentColor
        for (button, selector) in [(export,#selector(exportOne)), (all,#selector(exportAll)),
                                  (stopButton,#selector(cancel)), (filterReset,#selector(clearFilter))] {
            button.bezelStyle = .rounded
            button.target = self
            button.action = selector
        }
        export.toolTip = "选择导出位置，默认存入原视频旁的「标记」文件夹"
        all.toolTip = "每个已完成的片段单独导出为一个文件"
        filterReset.isBordered = false
        filterReset.font = .systemFont(ofSize: 12, weight: .medium)
        filterReset.contentTintColor = .controlAccentColor
        folder.run = { [weak self] _ in self?.onFolder?() }
        progress.isIndeterminate = false
        progress.maxValue = 1
        progress.controlSize = .small
        instruction.alignment = .left
        info.alignment = .left
        colorTitle.alignment = .left
        [colorTitle, instruction, filterReset, scroll, empty, hint, divider, export, all, folder,
         info, progress, stopButton].forEach(addSubview)
        updateActions()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        let small = h < 245
        let inset: CGFloat = w < 275 ? 10 : 15
        let left = inset + 48
        let gap = (w - inset - left) / 7
        colorTitle.frame = NSRect(x: inset, y: 13, width: 46, height: 18)
        for (i, button) in dots.enumerated() {
            button.frame = NSRect(x: left + CGFloat(i) * gap, y: 6, width: gap, height: 31)
        }
        let labelY: CGFloat = markingEnabled ? 40 : 11
        instruction.frame = NSRect(x: inset, y: labelY, width: w - 2*inset - (filter == nil ? 0 : 43), height: 18)
        filterReset.frame = NSRect(x: w-inset-40, y: labelY-3, width: 42, height: 24)
        instruction.isHidden = markingEnabled && small && filter == nil
        let top: CGFloat = instruction.isHidden || !markingEnabled ? 39 : 62
        let footer = max(top, h - (small && !busy ? 43 : 70))
        let height = max(0, footer - top - 3)
        // Switching tabs can select a clip before the scroll view has its real size.
        // Keep a visible selection in view on shrink, without undoing manual scrolling.
        let index = table.selectedRow
        if height < scroll.frame.height, index >= 0, scroll.documentVisibleRect.intersects(table.rect(ofRow: index)) {
            revealAfterLayout = true
        }
        scroll.frame = NSRect(x: 7, y: top, width: max(0, w - 14), height: height)
        table.tableColumns.first?.width = max(0, scroll.contentSize.width)
        if revealAfterLayout, index >= 0, height > 0 {
            revealAfterLayout = false
            DispatchQueue.main.async { [weak self] in
                guard let self, self.visible, self.table.selectedRow == index else { return }
                self.scroll.layoutSubtreeIfNeeded()
                self.table.scrollRowToVisible(index)
            }
        }
        empty.frame = NSRect(x: 4, y: scroll.frame.midY - 22, width: w-8, height: 20)
        hint.frame = NSRect(x: 4, y: scroll.frame.midY + 3, width: w-8, height: 18)
        divider.frame = NSRect(x: inset, y: footer, width: w - 2*inset, height: 1)
        folder.frame = NSRect(x: inset-1, y: footer+7, width: 30, height: 28)
        let bw = min(102, (w - 2*inset - 38)/2)
        export.frame = NSRect(x: w-inset-bw, y: footer+6, width: bw, height: 30)
        all.frame = NSRect(x: export.frame.minX - bw - 3, y: footer+6, width: bw, height: 30)
        stopButton.frame = export.frame
        progress.frame = NSRect(x: inset, y: footer+12, width: max(0, stopButton.frame.minX-inset-10), height: 14)
        info.isHidden = small && !busy
        info.frame = NSRect(x: inset, y: footer+39, width: w-2*inset, height: 18)
    }

    func setVisible(_ show: Bool) {
        visible = show
        if !show { queue.cancelAllOperations() }
        reload(reveal: show)
    }

    func update(file: URL?, timeline: MarkerTimeline, color: MarkerColor, temporary: Bool, focus: UUID?) {
        if source != file || temporary != self.temporary {
            filter = nil
            selected = nil
            exportDirectory = nil
        }
        source = file
        duration = timeline.duration
        points = timeline.points
        self.temporary = temporary
        if let focus {
            selected = focus
            if !displayed.contains(where: { $0.id == focus }) { filter = nil }
        }
        colorTitle.stringValue = timeline.pending == nil ? "新标记" : "当前段"
        for (button, tag) in zip(dots, MarkerColor.allCases) {
            button.image = tag.dot(selected: tag == color)
            button.setAccessibilitySelected(tag == color)
            button.toolTip = "\(colorTitle.stringValue) · \(tag.title)"
        }
        superview?.needsLayout = true
        reload(reveal: focus != nil)
    }

    private func reload(reveal: Bool) {
        queue.cancelAllOperations()
        rows = visible ? displayed : []
        let id = selected
        table.reloadData()
        if let index = rows.firstIndex(where: { $0.id == id }) ?? rows.indices.first {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            selected = rows[index].id
            if reveal { revealAfterLayout = true }
        } else {
            selected = visible ? nil : id
            revealAfterLayout = false
        }
        updateActions()
        needsLayout = true
    }

    private var chosen: ClipMarker? {
        rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil
    }

    func exporting(_ value: Double?, message: String = "") {
        busy = value != nil
        progress.doubleValue = value ?? 0
        progressText = message
        updateActions()
        needsLayout = true
    }

    private func updateActions() {
        let pending = points.first { $0.end == nil }
        export.isHidden = busy
        all.isHidden = busy
        folder.isHidden = busy
        stopButton.isHidden = !busy
        progress.isHidden = !busy
        folder.isEnabled = source != nil
        export.isEnabled = chosen?.end != nil
        all.isEnabled = rows.contains { $0.end != nil }
        all.title = filter == nil ? "导出全部…" : "导出筛选…"
        filterReset.isHidden = filter == nil
        var line = pending.map { "起点 " + MarkerTime.text($0.time) + " · 再点结束" } ?? "点击书签标记起点，再点标记结束"
        if !markingEnabled { line = "标记已关闭，悬停书签可开启" }
        if let filter {
            line = (markingEnabled ? "" : "标记已关闭 · ") + "\(filter.title) · \(rows.count) 个标记"
        }
        instruction.stringValue = line
        empty.isHidden = !rows.isEmpty
        hint.isHidden = !rows.isEmpty
        empty.stringValue = source == nil ? "请先打开视频" : filter == nil ? "还没有标记" : "没有这种颜色的标记"
        hint.stringValue = source == nil ? "打开本地视频后即可选取片段" : filter == nil ? "点上方的 ＋ 或播放栏的书签" : "点「全部」查看其他标记"
        if !markingEnabled, source != nil, filter == nil { hint.stringValue = "开启后，按 B 标记片段起止" }
        let folderText = temporary ? "无痕播放 · 标记仅在本次队列保留" : "默认位置 · 原视频旁的「标记」文件夹"
        info.stringValue = busy ? progressText : exportDirectory.map { "已导出到 · " + $0.lastPathComponent } ?? folderText
        info.toolTip = busy ? progressText : exportDirectory?.path ?? source.map { MarkerOutput.folder(for: $0).path }
    }

    func showFilter(from button: NSButton) {
        let menu = NSMenu()
        menu.markerItem("全部颜色", selected: filter == nil) { [weak self] in self?.clearFilter() }
        menu.addItem(.separator())
        menu.markerColors(selected: filter) { [weak self] color in self?.applyFilter(color) }
        menu.popUp(positioning: nil, at: .zero, in: button)
    }
    func applyFilter(_ color: MarkerColor?) {
        filter = color
        reload(reveal: true)
    }
    @objc private func clearFilter() { applyFilter(nil) }
    @objc private func pick(_ button: NSButton) { onChoose?(MarkerColor.allCases[button.tag]) }
    @objc private func cancel() { onCancel?() }
    @objc private func exportOne() {
        if let chosen, chosen.end != nil, !busy { onExport?([chosen]) }
    }
    @objc private func exportAll() {
        let ready = rows.filter { $0.end != nil }
        if !busy && !ready.isEmpty { onExport?(ready) }
    }
    @objc private func jump() { if let chosen { onSeek?(chosen.time) } }
    @objc private func editClicked() { if let chosen { edit(chosen) } }

    private func colors(_ point: ClipMarker) -> NSMenu {
        let menu = NSMenu()
        menu.markerColors(selected: point.color) { [weak self] color in
            var edited = point
            edited.color = color
            self?.onChange?(edited)
        }
        return menu
    }

    private func menu(_ point: ClipMarker) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.markerItem("回到起点", symbol: "arrow.uturn.backward") { [weak self] in self?.onSeek?(point.time) }
        if let end = point.end {
            menu.markerItem("跳到终点", symbol: "arrow.right.to.line") { [weak self] in self?.onSeek?(end) }
        } else {
            menu.markerItem("在当前位置结束", symbol: "stop.circle", enabled: markingEnabled) { [weak self] in self?.onAdd?() }
        }
        menu.markerItem("编辑名称与时间…", symbol: "pencil") { [weak self] in self?.edit(point) }
        menu.markerItem("标记颜色", color: point.color) {}.submenu = colors(point)
        menu.addItem(.separator())
        menu.markerItem("导出片段…", symbol: "square.and.arrow.up", enabled: !busy && point.end != nil) {
            [weak self] in self?.onExport?([point])
        }
        menu.addItem(.separator())
        menu.markerItem(point.end == nil ? "取消起点" : "删除标记", symbol: "trash") { [weak self] in
            self?.onDelete?(point.id)
        }
        return menu
    }

    private func edit(_ point: ClipMarker) {
        guard let window, window.attachedSheet == nil, let source else { return }
        MarkerEditor.present(point, duration: duration, on: window) { [weak self] changed in
            guard let self, self.source == source, self.points.contains(point) else { return }
            self.onChange?(changed)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableViewSelectionDidChange(_ notification: Notification) {
        if let chosen { selected = chosen.id }
        updateActions()
    }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { MarkerSelection() }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let source, rows.indices.contains(row) else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("marker")
        let view = table.makeView(withIdentifier: identifier, owner: self) as? MarkerRow ?? MarkerRow(frame: .zero)
        view.identifier = identifier
        let point = rows[row]
        view.configure(point, source: source, duration: duration, queue: queue)
        view.rowMenu = { [weak self] in self?.menu(point) }
        view.chooseColor = { [weak self] button in self?.colors(point).popUp(positioning: nil, at: .zero, in: button) }
        return view
    }
}
