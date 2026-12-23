import AppKit

/// Secondary clicks change mode without triggering the primary action.
final class PlaylistTrashButton: NSButton {
    var onToggle: (() -> Void)?
    var sourceFile: URL?
    private(set) var press: (file: URL, trashesSource: Bool, request: PlaylistTrashRequest?)?
    private(set) var trashesSource = false {
        didSet {
            image = NSImage(systemSymbolName: trashesSource ? "trash.fill" : "trash", accessibilityDescription: nil)
            // An accessory-bar bezel may draw a monochrome template even with a red tint.
            let regular = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            symbolConfiguration = trashesSource ? regular.applying(.init(paletteColors: [.systemRed])) : regular
            contentTintColor = trashesSource ? .systemRed : nil
            onToggle?()
        }
    }

    func resetMode() {
        if trashesSource { trashesSource = false }
    }

    @objc func changeMode(_ sender: NSSwitch) {
        trashesSource = sender.state == .on
    }

    override func rightMouseDown(with event: NSEvent) {
        if event.clickCount < 2 && (isEnabled || trashesSource) { trashesSource.toggle() }
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        // A double-click must not remove the file that replaces the first one.
        guard event.clickCount < 2, let sourceFile else { return }
        press = (sourceFile, trashesSource, trashesSource ? PlaylistTrashRequest(sourceFile) : nil)
        defer { press = nil }
        super.mouseDown(with: event)
    }
}

/// Selecting a row never changes the playback cursor in the shared library.
final class PlaylistPanel: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    var onPlay: ((Int) -> Void)?
    var onOpenTab: ((Int) -> Void)?
    var onRevealFile: ((URL) -> Void)?
    var onSeek: ((URL, Double) -> Void)?
    var onRemove: ((Int) -> Void)?
    var onTrash: ((PlaylistTrashRequest?) -> Void)?
    var onAdd: (() -> Void)?
    var onAddFolderVideos: ((URL) -> Void)?
    var onClose: (() -> Void)?
    var onMove: ((Int, Int) -> Void)?
    var onClearHistory: (() -> Void)?
    var onOpenPlaylist: (() -> Void)?

    private(set) weak var library: MediaLibrary?
    private let search = NSSearchField()
    private let searchButton = NSButton()
    let trashButton = PlaylistTrashButton(frame: .zero)
    let trashPopup: HoverSwitchPopup
    private let trashPanel: NSPanel
    private var visibleIndices: [Int] = []
    private var playedPaths = Set<String>()
    private static let dragType = NSPasteboard.PasteboardType("app.motplayer.local-playlist-row")
    private var draggedFile: URL?

    private let posters = PlaylistThumbnails()
    private let scrubber = FrameScrubber()
    private let sizeDivider = NSBox()
    let settingsButton = ActionButton("gearshape", "播放列表设置", size: 16)
    private static let controlsKey = "playlist.showThumbnailSizeControls"
    private(set) var showsSizeControls = UserDefaults.standard.bool(forKey: PlaylistPanel.controlsKey)
    private let smaller = NSButton()
    private let larger = NSButton()
    private let sizeSlider = NSSlider()
    private static let sizeKey = "playlist.thumbnailSize"
    private var thumbnailSize: CGFloat = PlaylistRowLayout.standard
    private var lastRowLayout: PlaylistRowLayout?
    private var isOpen = false
    private var items: [URL] = []
    private var currentIndex: Int?
    private var selectedFile: URL?
    private var revealCurrent = false
    let listTab = NSButton(title: "播放列表", target: nil, action: nil)
    let markerTab = NSButton(title: "标记", target: nil, action: nil)
    private let indicator = NSBox()
    let markers = MarkerPanel(frame: .zero)
    private(set) var showingMarkers = false
    private let addButton = NSButton()
    private let closeButton = NSButton()
    private let divider = NSBox()
    private let scroll = NSScrollView()
    private let table = PlaylistTable()
    private let emptyLabel = NSTextField(labelWithString: "播放列表为空")
    private let emptyButton = NSButton(title: "添加文件…", target: nil, action: nil)

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        trashPopup = HoverSwitchPopup(anchor: trashButton, label: "移到废纸篓",
                                     help: "开启后点击红色垃圾桶会直接把源文件移到废纸篓。关闭后只从播放列表移除。", showLabel: true)
        trashPanel = trashPopup.makeFloatingPanel()
        super.init(frame: frame)
        for tab in [listTab, markerTab] {
            tab.isBordered = false
            tab.bezelStyle = .accessoryBar
            tab.setButtonType(.momentaryChange)
            tab.target = self
            tab.action = #selector(switchTab(_:))
            tab.setAccessibilityLabel(tab.title)
        }
        indicator.boxType = .custom
        indicator.borderWidth = 0
        indicator.cornerRadius = 1
        indicator.fillColor = .controlAccentColor
        markers.isHidden = true
        configure(searchButton, symbol: "magnifyingglass", title: "搜索播放列表", action: #selector(toggleSearch))
        configure(trashButton, symbol: "trash", title: "从列表移除", action: #selector(removeSelection))
        trashButton.onToggle = { [weak self] in self?.updateTrashButton() }
        trashPopup.toggle.target = trashButton
        trashPopup.toggle.action = #selector(PlaylistTrashButton.changeMode(_:))
        trashPopup.canPresent = { [weak self] in
            guard let self else { return false }
            return self.isOpen && !self.showingMarkers && self.window?.attachedSheet == nil
                && (self.trashButton.isEnabled || self.trashButton.trashesSource)
        }
        searchButton.isHidden = true
        search.placeholderString = "搜索文件名"
        search.delegate = self
        search.isHidden = true
        search.setAccessibilityLabel("搜索播放列表")
        configure(addButton, symbol: "plus", title: "添加文件", action: #selector(addFiles))
        configure(closeButton, symbol: "xmark", title: "关闭播放列表", action: #selector(closeList))
        divider.boxType = .separator
        sizeDivider.boxType = .separator
        configure(smaller, symbol: "minus", title: "缩小缩略图", action: #selector(changeSize(_:)))
        configure(larger, symbol: "plus", title: "放大缩略图", action: #selector(changeSize(_:)))
        sizeSlider.minValue = PlaylistRowLayout.minimum
        sizeSlider.maxValue = PlaylistRowLayout.maximum
        sizeSlider.isContinuous = true
        sizeSlider.controlSize = .small
        sizeSlider.trackFillColor = .systemBlue
        sizeSlider.target = self
        sizeSlider.action = #selector(changeSize(_:))
        sizeSlider.setAccessibilityLabel("缩略图大小")
        sizeSlider.toolTip = "拖动调节预览图片大小"
        updateSizeControls()
        UserDefaults.standard.register(defaults: [Self.sizeKey: Double(PlaylistRowLayout.standard)])
        sizeSlider.doubleValue = UserDefaults.standard.double(forKey: Self.sizeKey)
        thumbnailSize = sizeSlider.doubleValue
        updateSizeButtons()

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("playlist"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.style = .plain
        table.headerView = nil
        table.rowHeight = PlaylistRowLayout(width: 300, size: thumbnailSize).rowHeight
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .regular
        table.allowsMultipleSelection = false
        table.backgroundColor = .clear
        table.focusRingType = .none
        table.autoresizingMask = .width
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(playClicked)
        table.rowMenu = { [weak self] in self?.makeMenu(for: $0) }
        table.registerForDraggedTypes([Self.dragType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.setDraggingSourceOperationMask([], forLocal: false)
        table.setAccessibilityLabel("播放列表")
        table.setAccessibilityHelp("单击选中，双击播放")
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        scroll.isHidden = true

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyButton.bezelStyle = .accessoryBar
        emptyButton.target = self
        emptyButton.action = #selector(emptyAction)
        emptyButton.isBordered = false
        emptyButton.contentTintColor = .systemBlue
        [listTab, markerTab, search, searchButton, trashButton, addButton, closeButton, divider, scroll, emptyLabel, emptyButton,
         sizeDivider, settingsButton, smaller, sizeSlider, larger, indicator, markers].forEach(addSubview)
        updateTabStyle()
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
            name: NSScrollView.willStartLiveScrollNotification, object: scroll)
    }

    required init?(coder: NSCoder) { nil }

    private func configure(_ button: NSButton, symbol: String, title: String, action: Selector) {
        button.title = ""
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.imagePosition = .imageOnly
        button.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        button.bezelStyle = .accessoryBar
        button.showsBorderOnlyWhileMouseInside = true
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.target = self
        button.action = action
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let compact = width < 282
        let left: CGFloat = compact ? 9 : 14
        let slot: CGFloat = compact ? 27 : 32
        let closeX = width - (compact ? 34 : 42)
        let start = closeX - (showingMarkers ? 2 : 3) * slot
        let area = max(0, start - left - 2)
        let listWidth = min(floor(area * 0.6), compact ? 81 : 96)
        let markWidth = min(76, max(0, area - listWidth))
        let fontSize: CGFloat = compact ? 12 : 13.5
        for (button, label, n, x, w) in [(listTab,"播放列表",items.count,left,listWidth),
                                           (markerTab,"标记",markers.count,left+listWidth,markWidth)] {
            let selected = (button === markerTab) == showingMarkers
            let font = NSFont.systemFont(ofSize: fontSize, weight: selected ? .semibold : .medium)
            let title = NSMutableAttributedString(string: label, attributes: [.font: font,
                .foregroundColor: selected ? NSColor.labelColor : NSColor.secondaryLabelColor])
            let count = NSAttributedString(string: "  \(n)", attributes: [.font: NSFont.monospacedDigitSystemFont(
                ofSize: fontSize-2, weight: .medium), .foregroundColor: NSColor.secondaryLabelColor])
            if title.size().width + count.size().width < w - 5 { title.append(count) }
            if !button.attributedTitle.isEqual(to: title) { button.attributedTitle = title }
            button.frame = NSRect(x: x, y: 19, width: w, height: 32)
        }
        let tab = showingMarkers ? markerTab : listTab
        indicator.frame = NSRect(x: tab.frame.minX + 6, y: 58, width: max(0, tab.frame.width - 12), height: 2)
        search.frame = NSRect(x: 13, y: 66, width: max(0, width - 26), height: 26)
        searchButton.frame = NSRect(x: start, y: 21, width: 27, height: 28)
        trashButton.frame = NSRect(x: closeX - 2 * slot, y: 21, width: 27, height: 28)
        if !trashPopup.isHidden { trashPopup.place() }
        addButton.frame = NSRect(x: closeX - slot, y: 21, width: 27, height: 28)
        closeButton.frame = NSRect(x: closeX, y: 21, width: 27, height: 28)
        markers.frame = NSRect(x: 0, y: 61, width: width, height: max(0, bounds.height-61))
        divider.frame = NSRect(x: 16, y: 60, width: max(0, width - 32), height: 1)
        let footer = bounds.height - 50
        sizeDivider.frame = NSRect(x: 16, y: footer, width: max(0, width - 32), height: 1)
        settingsButton.frame = NSRect(x: 12, y: footer + 8, width: 32, height: 32)
        smaller.frame = NSRect(x: 53, y: footer + 10, width: 28, height: 28)
        larger.frame = NSRect(x: width - 41, y: footer + 10, width: 28, height: 28)
        sizeSlider.frame = NSRect(x: 84, y: footer + 13, width: max(0, width - 129), height: 22)
        let top: CGFloat = search.isHidden ? 67 : 98
        scroll.frame = NSRect(x: 8, y: top, width: max(0, width - 16), height: max(0, footer - top - 6))
        updateRowLayout()
        emptyLabel.frame = NSRect(x: 0, y: scroll.frame.midY - 19, width: width, height: 19)
        emptyButton.frame = NSRect(x: bounds.midX - 50, y: scroll.frame.midY + 2, width: 100, height: 24)
        if !showingMarkers, revealCurrent, let currentIndex, scroll.contentSize.height > 0 {
            revealCurrent = false
            table.scrollRowToVisible(currentIndex)
        }
    }

    @objc private func switchTab(_ sender: NSButton) { showMarkers(sender === markerTab) }

    func showMarkers(_ show: Bool) {
        guard show != showingMarkers else { return }
        if show {
            endSearch()
            scrubber.end(immediate: true)
            posters.cancelRequests()
        }
        showingMarkers = show
        updateTabStyle()
        if isOpen && !show { reloadRows() }
        markers.setVisible(show && isOpen)
        window?.makeFirstResponder(window?.contentView)
    }

    private func updateTabStyle() {
        markers.isHidden = !showingMarkers
        trashButton.isHidden = showingMarkers
        if showingMarkers { resetTrashMode() }
        listTab.setAccessibilitySelected(!showingMarkers)
        markerTab.setAccessibilitySelected(showingMarkers)
        for control in [settingsButton, sizeDivider] { control.isHidden = showingMarkers }
        updateSizeControls(restoreFocus: false)
        if showingMarkers {
            configure(searchButton, symbol: "line.3.horizontal.decrease.circle", title: "按颜色筛选标记", action: #selector(filterMarkers))
        } else if search.isHidden {
            configure(searchButton, symbol: "magnifyingglass", title: "搜索播放列表", action: #selector(toggleSearch))
        }
        updateAddButton()
        let close = showingMarkers ? "关闭标记" : "关闭播放列表"
        closeButton.toolTip = close
        closeButton.setAccessibilityLabel(close)
        updateListVisibility()
        needsLayout = true
    }

    func setMarkingEnabled(_ enabled: Bool) {
        guard markers.markingEnabled != enabled else { return }
        markers.markingEnabled = enabled
        updateAddButton()
    }

    private func updateAddButton() {
        let add = showingMarkers ? "添加标记" : "添加文件"
        addButton.isEnabled = !showingMarkers || markers.markingEnabled
        addButton.toolTip = addButton.isEnabled ? add : "标记已关闭，悬停书签可开启"
        addButton.setAccessibilityLabel(add)
    }

    @objc private func filterMarkers() { markers.showFilter(from: searchButton) }

    private func updateListVisibility() {
        searchButton.isHidden = !showingMarkers && search.isHidden && (library?.items.isEmpty ?? true)
        if library?.items.isEmpty != false { resetTrashMode() }
        updateTrashButton()
        scroll.isHidden = showingMarkers || items.isEmpty
        emptyLabel.isHidden = showingMarkers || !items.isEmpty
        emptyButton.isHidden = emptyLabel.isHidden
    }

    func toggleSizeControls() {
        showsSizeControls.toggle()
        UserDefaults.standard.set(showsSizeControls, forKey: Self.controlsKey)
        updateSizeControls()
    }

    private func updateSizeControls(restoreFocus: Bool = true) {
        settingsButton.highlightedAction = showsSizeControls
        for control in [smaller, sizeSlider, larger] { control.isHidden = showingMarkers || !showsSizeControls }
        if restoreFocus && !showsSizeControls { window?.makeFirstResponder(window?.contentView) }
    }

    private func updateSizeButtons() {
        smaller.isEnabled = thumbnailSize > PlaylistRowLayout.minimum
        larger.isEnabled = thumbnailSize < PlaylistRowLayout.maximum
    }

    @objc private func changeSize(_ sender: NSControl) {
        if sender === smaller { sizeSlider.doubleValue = thumbnailSize - 16 }
        if sender === larger { sizeSlider.doubleValue = thumbnailSize + 16 }
        let next = sizeSlider.doubleValue.rounded()
        guard next != thumbnailSize else { return }
        thumbnailSize = next
        updateSizeButtons()
        updateRowLayout()
        UserDefaults.standard.set(Double(next), forKey: Self.sizeKey)
    }

    private func updateRowLayout() {
        let width = scroll.contentSize.width
        guard width > 0 else { return }
        let layout = PlaylistRowLayout(width: width, size: thumbnailSize)
        guard layout != lastRowLayout else { return }
        lastRowLayout = layout
        let oldHeight = table.rowHeight
        let firstRow = scroll.contentView.bounds.minY / max(1, oldHeight)
        let currentVisible = currentIndex.map { index in
            let visible = scroll.contentView.bounds
            return visible.contains(CGPoint(x: visible.midX, y: (CGFloat(index) + 0.5) * oldHeight))
        } ?? false
        if oldHeight != layout.rowHeight {
            table.rowHeight = layout.rowHeight
            table.layoutSubtreeIfNeeded()
            // Keep the same part of the list visible while resizing.
            var origin = firstRow * layout.rowHeight
            if currentVisible, let currentIndex {
                let y = CGFloat(currentIndex) * layout.rowHeight
                origin = min(y, max(origin, y + layout.rowHeight - scroll.contentSize.height))
            }
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, origin)))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        table.enumerateAvailableRowViews { [self] row, _ in
            (row.view(atColumn: 0) as? ItemView)?.setSize(thumbnailSize)
        }
    }

    func focusSearch() {
        showMarkers(false)
        search.isHidden = false
        needsLayout = true
        searchButton.isHidden = false
        configure(searchButton, symbol: "xmark.circle", title: "结束搜索", action: #selector(toggleSearch))
        window?.makeFirstResponder(search)
        search.selectText(nil)
    }

    @objc private func toggleSearch() {
        if search.isHidden { focusSearch() } else { endSearch() }
    }

    func endSearch() {
        guard !search.isHidden else { return }
        if search.currentEditor() != nil { window?.makeFirstResponder(window?.contentView) }
        search.stringValue = ""
        search.isHidden = true
        needsLayout = true
        configure(searchButton, symbol: "magnifyingglass", title: "搜索播放列表", action: #selector(toggleSearch))
        if let library { refresh(library) }
    }

    func controlTextDidChange(_ obj: Notification) {
        if let library { refresh(library) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard control === search, !textView.hasMarkedText() else { return false }
        if command == #selector(NSResponder.cancelOperation(_:)) {
            endSearch()
            return true
        }
        if command == #selector(NSResponder.insertNewline(_:)), let index = visibleIndices.first {
            window?.makeFirstResponder(window?.contentView)
            onPlay?(index)
            return true
        }
        return false
    }

    func refresh(_ library: MediaLibrary) {
        self.library = library
        let indices = library.indices(matching: search.stringValue)
        let files = indices.map { library.items[$0] }
        let playingRow = library.currentIndex.flatMap { indices.firstIndex(of: $0) }
        let played = library.playedPaths
        let noMatch = !search.isHidden && !search.stringValue.isEmpty
        searchButton.isHidden = !showingMarkers && search.isHidden && library.items.isEmpty
        emptyLabel.stringValue = noMatch ? "没有匹配的文件" : "播放列表为空"
        emptyButton.title = noMatch ? "结束搜索" : "添加文件…"
        guard files != items || visibleIndices != indices || currentIndex != playingRow || played != playedPaths else { return }
        let oldURL = currentIndex.map { items[$0] }
        endPreview()
        visibleIndices = indices
        items = files
        currentIndex = playingRow
        playedPaths = played
        updateListVisibility()
        if let selectedFile, !library.items.contains(selectedFile) { self.selectedFile = nil }
        if isOpen && !showingMarkers { reloadRows() }
        if oldURL != library.current { revealCurrent = currentIndex != nil }
        needsLayout = true
    }

    func setOpen(_ value: Bool) {
        isOpen = value
        if !value { resetTrashMode() }
        markers.setVisible(showingMarkers && value)
        if value && !showingMarkers {
            revealCurrent = true
            reloadRows()
            needsLayout = true
        } else {
            endSearch()
            scrubber.end(immediate: true)
            posters.cancelRequests()
        }
    }

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
    @objc private func scrolled() { endPreview() }
    func endPreview() { scrubber.end() }

    func refreshRotatedFile(_ file: URL) {
        guard isOpen, !showingMarkers, items.contains(file) else { return }
        posters.cancelRequests()
        reloadRows()
    }

    func discardQueuePreviews() {
        endSearch()
        scrubber.end(immediate: true)
        posters.discardAll()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    private func reloadRows() {
        // A sort, filter or drag can give the old row number to a different file.
        let file = selectedFile
        table.reloadData()
        if let file, let row = items.firstIndex(of: file) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
        selectedFile = file
        updateTrashButton()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = table.selectedRow
        selectedFile = items.indices.contains(row) ? items[row] : nil
        updateTrashButton()
    }

    // A filtered-out selection must never redirect a click to another file.
    private var removalRow: Int? {
        if let selectedFile {
            let row = table.selectedRow
            return items.indices.contains(row) && items[row] == selectedFile ? row : nil
        }
        return currentIndex
    }

    private func resetTrashMode() {
        trashPopup.dismiss()
        trashButton.resetMode()
    }

    private func updateTrashButton() {
        let action = trashButton.trashesSource ? "将源文件移到废纸篓" : "从列表移除"
        let file = removalRow.map { items[$0] }
        trashButton.sourceFile = file
        trashButton.isEnabled = !showingMarkers && file != nil
        trashPopup.toggle.state = trashButton.trashesSource ? .on : .off
        trashButton.toolTip = nil
        trashButton.setAccessibilityLabel(action)
        trashButton.setAccessibilityHelp((file?.lastPathComponent ?? "请先选择文件") + "，悬停或右键可切换移除方式")
    }

    @objc private func removeSelection() {
        guard !showingMarkers, let row = removalRow else { return }
        let press = trashButton.press
        if let press, press.file != items[row] || press.trashesSource != trashButton.trashesSource { return }
        if trashButton.trashesSource {
            // Keyboard and accessibility actions have no preceding mouse-down.
            if let press { onTrash?(press.request) }
            else { onTrash?(PlaylistTrashRequest(items[row])) }
        } else {
            onRemove?(visibleIndices[row])
        }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        PlaylistRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("playlistItem")
        let cell = tableView.makeView(withIdentifier: id, owner: self) as? ItemView ?? ItemView()
        cell.identifier = id
        cell.setSize(thumbnailSize)
        cell.thumbnail.onSeek = onSeek
        cell.thumbnail.onImageClick = { [weak self] file, clicks in
            guard let self, let row = self.items.firstIndex(of: file) else { return }
            self.table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            if clicks == 2 { self.playRow(row) }
        }
        cell.display(items[row], current: currentIndex == row, played: playedPaths.contains(items[row].path),
                     cache: isOpen ? posters : nil, scrubber: scrubber)
        return cell
    }

    // Only our own table can reorder rows. The drag pasteboard contains
    // neither paths nor file URLs, leaving external file drops to PlayerSurface.
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard items.indices.contains(row), items.count > 1 else { return nil }
        endPreview()
        draggedFile = items[row]
        let marker = NSPasteboardItem()
        marker.setString("row", forType: Self.dragType)
        return marker
    }

    private func dropTarget(_ info: NSDraggingInfo, before row: Int) -> (from: Int, to: Int)? {
        guard let source = info.draggingSource as? NSTableView, source === table,
              info.draggingPasteboard.availableType(from: [Self.dragType]) != nil,
              let draggedFile, let from = items.firstIndex(of: draggedFile) else { return nil }
        return MediaLibrary.dropTarget(from: from, before: row, visible: visibleIndices)
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        var boundary = row
        if operation == .on, items.indices.contains(row),
           table.convert(info.draggingLocation, from: nil).y > table.rect(ofRow: row).midY {
            boundary += 1
        }
        guard dropTarget(info, before: boundary) != nil else { return [] }
        table.setDropRow(boundary, dropOperation: .above)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        guard let target = dropTarget(info, before: row), let onMove else { return false }
        onMove(target.from, target.to)
        return true
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                   endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        draggedFile = nil
    }

    @objc private func emptyAction() {
        if !search.isHidden && !search.stringValue.isEmpty { endSearch() } else { addFiles() }
    }

    @objc private func addFiles() {
        if showingMarkers { markers.onAdd?() } else { onAdd?() }
    }
    @objc private func closeList() { onClose?() }

    @objc private func playClicked() { playRow(table.clickedRow) }

    private func playRow(_ row: Int) {
        guard items.indices.contains(row) else { return }
        endPreview()
        onPlay?(visibleIndices[row])
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        showingMarkers ? nil : makeMenu(for: -1)
    }

    private func makeMenu(for row: Int) -> NSMenu {
        trashPopup.dismiss()
        endPreview()
        let menu = NSMenu()
        menu.autoenablesItems = false
        let file = items.indices.contains(row) ? items[row] : nil
        @discardableResult
        func add(_ title: String, _ symbol: String, _ action: Selector, enabled: Bool = true) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.isEnabled = enabled
            item.representedObject = file
            return item
        }
        if let file {
            add("播放", "play.fill", #selector(playItem))
            add("在新标签页中打开", "plus.square.on.square", #selector(openItemInTab))
            add(PlayerAction.revealFile.title, "folder", #selector(revealItem))
            if let library, library.showsPlayed {
                let played = playedPaths.contains(file.path)
                add(played ? "标记为未播放" : "标记为已播放", played ? "circle" : "checkmark.circle",
                    #selector(togglePlayed), enabled: library.canMarkPlayed)
            }
            menu.addItem(.separator())
            add("上移", "arrow.up", #selector(moveItemUp), enabled: row > 0)
            add("下移", "arrow.down", #selector(moveItemDown), enabled: row + 1 < items.count)
            menu.addItem(.separator())
            add("从列表移除", "minus.circle", #selector(removeItem))
            let request = PlaylistTrashRequest(file)
            add("将源文件移到废纸篓", "trash", #selector(trashItem),
                enabled: request != nil).representedObject = request
            menu.addItem(.separator())
        }
        // Capture the source when the menu opens, even if playback advances.
        let source = file ?? library?.current ?? folderSourceWithoutPlayback
        let videos = add("添加当前目录的所有视频", "folder.badge.plus", #selector(addFolderVideos),
                         enabled: source != nil)
        videos.representedObject = source
        videos.toolTip = source.map { "将「\($0.deletingLastPathComponent().path)」中的视频追加到列表末尾，跳过已有项目和子目录。" }
            ?? "请先选择一个列表项目。"
        add("搜索播放列表", "magnifyingglass", #selector(searchList))
        let sort = menu.addItem(withTitle: "列表排序", action: nil, keyEquivalent: "")
        sort.image = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: nil)
        sort.isEnabled = (library?.items.count ?? 0) > 1
        let choices = NSMenu()
        for (index, title) in ["文件名升序", "文件名降序", "所在文件夹", "文件格式"].enumerated() {
            let item = choices.addItem(withTitle: title, action: #selector(sortByMenu), keyEquivalent: "")
            item.tag = index
            item.target = self
        }
        sort.submenu = choices
        add("保存当前列表…", "square.and.arrow.down", #selector(promptSavePlaylist),
            enabled: library?.items.isEmpty == false)
        add("管理播放列表…", "list.bullet.rectangle", #selector(managePlaylists))
        menu.addItem(.separator())
        add("清除播放记忆…", "trash", #selector(clearHistory))
        return menu
    }

    private var folderSourceWithoutPlayback: URL? {
        let row = table.selectedRow
        if items.indices.contains(row) { return items[row] }
        // A pending queue may have a single unambiguous folder before playback starts.
        guard let first = items.first else { return nil }
        let folder = first.deletingLastPathComponent()
        return items.dropFirst().allSatisfy { $0.deletingLastPathComponent() == folder } ? first : nil
    }

    @objc private func addFolderVideos(_ sender: NSMenuItem) {
        guard let file = sender.representedObject as? URL else { return }
        onAddFolderVideos?(file)
    }

    @objc private func clearHistory() { onClearHistory?() }
    @objc private func searchList() { focusSearch() }
    @objc private func sortByMenu(_ sender: NSMenuItem) { sortPlaylist(sender.tag) }

    func sortPlaylist(_ order: Int) {
        guard let library, let sort = MediaLibrary.SortOrder(rawValue: order) else { return }
        library.sort(sort)
        revealCurrent = true
        refresh(library)
    }

    @objc private func togglePlayed(_ sender: NSMenuItem) {
        guard let library, let file = sender.representedObject as? URL else { return }
        library.markPlayed(file, played: !playedPaths.contains(file.path))
        refresh(library)
    }

    // Resolve the URL again in case the playlist changed while the menu was open.
    private func index(of sender: NSMenuItem) -> Int? {
        guard let url = sender.representedObject as? URL else { return nil }
        return items.firstIndex(of: url)
    }

    @objc private func playItem(_ sender: NSMenuItem) {
        if let row = index(of: sender) { onPlay?(visibleIndices[row]) }
    }

    @objc private func openItemInTab(_ sender: NSMenuItem) {
        if let row = index(of: sender) { onOpenTab?(visibleIndices[row]) }
    }

    @objc private func revealItem(_ sender: NSMenuItem) {
        if let file = sender.representedObject as? URL { onRevealFile?(file) }
    }

    @objc private func moveItemUp(_ sender: NSMenuItem) {
        if let row = index(of: sender), row > 0 { onMove?(visibleIndices[row], visibleIndices[row - 1]) }
    }

    @objc private func moveItemDown(_ sender: NSMenuItem) {
        if let row = index(of: sender), row + 1 < items.count { onMove?(visibleIndices[row], visibleIndices[row + 1]) }
    }

    @objc private func removeItem(_ sender: NSMenuItem) {
        if let row = index(of: sender) { onRemove?(visibleIndices[row]) }
    }

    @objc private func trashItem(_ sender: NSMenuItem) {
        guard let request = sender.representedObject as? PlaylistTrashRequest,
              items.contains(request.file) else { return }
        onTrash?(request)
    }

    private final class PlaylistRowView: NSTableRowView {
        override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
        override func drawSelection(in dirtyRect: NSRect) {
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 2.5), xRadius: 10, yRadius: 10)
            NSColor.systemBlue.withAlphaComponent(0.22).setFill()
            path.fill()
            NSColor.systemBlue.withAlphaComponent(0.85).setStroke()
            path.stroke()
        }
    }

    private final class PlaylistTable: NSTableView {
        var rowMenu: ((Int) -> NSMenu?)?

        // Let the thumbnail consume a drag instead of the table's play action.
        override func hitTest(_ point: NSPoint) -> NSView? {
            if let parent = superview {
                let local = convert(point, from: parent)
                // A wrapping text field otherwise shows the system's text
                // services menu, bypassing the row's playlist commands.
                if NSApp.currentEvent?.type == .rightMouseDown, bounds.contains(local) { return self }
                let index = row(at: local)
                if index >= 0, let cell = view(atColumn: 0, row: index, makeIfNecessary: false) as? ItemView {
                    let thumb = cell.thumbnail
                    if thumb.interactive && thumb.bounds.contains(thumb.convert(local, from: self)) {
                        return thumb
                    }
                }
            }
            return super.hitTest(point)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            rowMenu?(row(at: convert(event.locationInWindow, from: nil)))
        }
    }

    private final class ItemView: NSTableCellView {
        let thumbnail = ScrubThumbnail(frame: .zero)
        private let nameLabel = NSTextField(wrappingLabelWithString: "")
        private let metadata = NSTextField(labelWithString: "")
        private let directoryLabel = NSTextField(labelWithString: "文件地址")
        private let directory = NSTextField(labelWithString: "")
        private let playing = NSImageView()
        private var current = false
        private var file: URL?
        private var size = PlaylistRowLayout.standard
        private var duration: String?
        private var titleWidth: CGFloat = 0
        override var isFlipped: Bool { true }

        func setSize(_ value: CGFloat) {
            guard size != value else { return }
            size = value
            needsLayout = true
        }

        override init(frame: NSRect) {
            super.init(frame: frame)
            nameLabel.isSelectable = false
            nameLabel.cell?.truncatesLastVisibleLine = true
            nameLabel.lineBreakMode = .byWordWrapping
            nameLabel.maximumNumberOfLines = 1
            metadata.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            metadata.textColor = .secondaryLabelColor
            metadata.lineBreakMode = .byClipping
            metadata.maximumNumberOfLines = 2
            for field in [directoryLabel, directory] {
                field.font = .systemFont(ofSize: 11)
                field.textColor = .secondaryLabelColor
                field.maximumNumberOfLines = 1
            }
            directoryLabel.setAccessibilityElement(false)
            directory.setAccessibilityLabel(directoryLabel.stringValue)
            playing.symbolConfiguration = .init(pointSize: 13, weight: .medium)
            [thumbnail, nameLabel, metadata, directoryLabel, directory, playing].forEach(addSubview)
        }

        required init?(coder: NSCoder) { nil }

        func display(_ url: URL, current: Bool, played: Bool, cache: PlaylistThumbnails?, scrubber: FrameScrubber) {
            file = url
            self.current = current
            playing.isHidden = !current && !played
            let status = played ? "已播放" : "当前项目"
            playing.image = NSImage(systemSymbolName: played ? "checkmark.circle.fill" : "waveform",
                                    accessibilityDescription: status)
            playing.contentTintColor = current ? .systemBlue : .secondaryLabelColor
            playing.toolTip = status
            nameLabel.stringValue = url.lastPathComponent
            nameLabel.font = .systemFont(ofSize: 13, weight: current ? .semibold : .medium)
            nameLabel.textColor = .labelColor
            titleWidth = (nameLabel.stringValue as NSString).size(withAttributes: [.font: nameLabel.font!]).width + 5
            nameLabel.toolTip = url.lastPathComponent
            let folder = url.deletingLastPathComponent().path
            directory.stringValue = (folder as NSString).abbreviatingWithTildeInPath
            directory.toolTip = folder
            directoryLabel.toolTip = folder
            directory.setAccessibilityValue(folder)
            duration = nil
            thumbnail.configure(url, scrubber: scrubber)
            cache?.request(url, owner: thumbnail) { [weak self] result in
                guard let self, self.file == url, let result else { return }
                self.thumbnail.apply(result)
                if result.duration > 0 {
                    self.duration = clockText(result.duration)
                    self.needsLayout = true
                }
            }
            needsDisplay = true
            needsLayout = true
        }

        override func layout() {
            super.layout()
            let base = PlaylistRowLayout(width: bounds.width, size: size)
            let layout = titleWidth > base.title.width
                ? PlaylistRowLayout(width: bounds.width, size: size, longName: true) : base
            thumbnail.frame = layout.thumbnail
            if nameLabel.maximumNumberOfLines != layout.titleLines {
                nameLabel.maximumNumberOfLines = layout.titleLines
            }
            nameLabel.frame = layout.title
            let ext = file?.pathExtension.uppercased() ?? ""
            var text = ext
            if let duration {
                text = duration + (layout.splitDetails ? "\n" : "  ·  ") + ext
                if !layout.splitDetails {
                    let attrs: [NSAttributedString.Key: Any] = [.font: metadata.font!]
                    let maxWidth = layout.details.width - 5
                    if (text as NSString).size(withAttributes: attrs).width > maxWidth {
                        text = duration + " " + ext
                        if (text as NSString).size(withAttributes: attrs).width > maxWidth { text = duration }
                    }
                }
            }
            if metadata.stringValue != text { metadata.stringValue = text }
            metadata.frame = layout.details
            let labelWidth = ceil(directoryLabel.intrinsicContentSize.width) + 6
            let (caption, path) = layout.directory.divided(atDistance: labelWidth, from: .minXEdge)
            directoryLabel.frame = caption
            // In a very narrow column, keep as much of the folder name as possible.
            let mode: NSLineBreakMode = path.width < 70 ? .byTruncatingHead : .byTruncatingMiddle
            if directory.lineBreakMode != mode { directory.lineBreakMode = mode }
            directory.frame = path
            playing.frame = layout.playing
        }

        override func draw(_ dirtyRect: NSRect) {
            guard current else { return }
            NSColor.systemBlue.withAlphaComponent(0.16).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 2), xRadius: 10, yRadius: 10).fill()
        }
    }
}
