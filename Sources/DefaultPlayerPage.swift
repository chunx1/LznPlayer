import AppKit

private final class FormatTable: NSTableView {
    var handle: ((NSEvent) -> Bool)?
    override func keyDown(with event: NSEvent) {
        if handle?(event) != true { super.keyDown(with: event) }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, handle?(event) == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class FormatRow: NSTableCellView {
    static func ownerOffset(_ width: CGFloat) -> CGFloat { max(146, round(width * 0.40)) }

    let toggle = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let fixed = NSTextField(labelWithString: "")
    let appIcon = NSImageView()
    let owner = NSTextField(labelWithString: "")
    let stateIcon = NSImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        toggle.font = .systemFont(ofSize: 13, weight: .medium)
        fixed.font = toggle.font
        owner.font = .systemFont(ofSize: 13)
        owner.lineBreakMode = .byTruncatingTail
        appIcon.imageScaling = .scaleProportionallyUpOrDown
        [toggle, fixed, appIcon, owner, stateIcon].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let x = Self.ownerOffset(bounds.width)
        toggle.frame = NSRect(x: 6, y: 4, width: x - 10, height: 23)
        fixed.frame = NSRect(x: 28, y: 7, width: x - 30, height: 18)
        appIcon.frame = NSRect(x: x, y: 5, width: 21, height: 21)
        owner.frame = NSRect(x: x + 26, y: 7, width: max(1, bounds.width - x - 55), height: 17)
        stateIcon.frame = NSRect(x: toggle.isHidden ? 6 : bounds.width - 30, y: 6, width: 19, height: 19)
    }
}

/// This page owns its scroll position and selection independently of playback updates.
final class DefaultPlayerPage: NSView, NSTableViewDelegate, NSTableViewDataSource {
    private let service: MediaAssociations
    private let groups = NSSegmentedControl(labels: ["视频", "音频"], trackingMode: .selectOne,
                                             target: nil, action: nil)
    private let all = NSButton(checkboxWithTitle: "全选视频", target: nil, action: nil)
    private let formatHeader = NSTextField(labelWithString: "")
    private let ownerHeader = NSTextField(labelWithString: "当前默认应用")
    private let completed = NSTextField(labelWithString: "")
    private let checkmark = NSImageView()
    private let summary = NSTextField(labelWithString: "")
    private let reload = NSButton(title: "刷新", target: nil, action: nil)
    private let scroll = NSScrollView()
    private let table = FormatTable()
    private let hint = NSTextField(labelWithString: "")
    private let apply = NSButton(title: "一键设为默认", target: nil, action: nil)
    private var kind = MediaFormat.Kind.video
    private var rows: [MediaAssociations.Status] = []
    private struct Selection {
        var checked: Set<String>
        var failures: [String: String] = [:]
        var stopped = false
        var applied = false
    }
    private var selections: [MediaFormat.Kind: Selection] = [:]
    private var selection: Selection {
        get { selections[kind] ?? Selection(checked: available) }
        set { selections[kind] = newValue }
    }
    private var available: Set<String> { Set(rows.filter(\.available).map { $0.format.id }) }
    private var request: Task<Void, Never>?
    private var busy: Bool { request != nil }
    override var isFlipped: Bool { true }

    init(service: MediaAssociations? = nil) {
        self.service = service ?? MediaAssociations()
        super.init(frame: .zero)
        groups.selectedSegment = 0
        groups.setAccessibilityLabel("媒体类别")
        groups.target = self
        groups.action = #selector(switchGroup)
        all.target = self
        all.action = #selector(toggleAll)
        all.allowsMixedState = true
        all.toolTip = "全选或取消选择当前类别中可更改的格式 (⌘A)"
        all.font = .systemFont(ofSize: 12, weight: .medium)
        for label in [formatHeader, ownerHeader] {
            label.font = all.font
            label.textColor = .secondaryLabelColor
        }
        completed.font = .systemFont(ofSize: 13, weight: .medium)
        checkmark.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
        checkmark.contentTintColor = .systemGreen
        checkmark.imageScaling = .scaleProportionallyUpOrDown
        reload.target = self
        reload.action = #selector(refresh)
        reload.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        reload.imagePosition = .imageLeading
        reload.controlSize = .small
        apply.target = self
        apply.action = #selector(applySelection)
        summary.toolTip = "同一行的扩展名共用一个默认应用，按一项统计。"
        summary.alignment = .right
        for label in [summary, hint] {
            label.font = .systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
        }
        let col = NSTableColumn(identifier: .init("format"))
        col.title = "文件格式"
        col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.headerView = nil
        table.style = .fullWidth
        table.rowHeight = 31
        table.intercellSpacing = NSSize(width: 0, height: 1)
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.setAccessibilityLabel("文件格式与当前默认应用")
        table.dataSource = self
        table.delegate = self
        table.handle = { [weak self] event in self?.handle(event) ?? false }
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 9
        scroll.layer?.masksToBounds = true
        scroll.documentView = table
        [groups, all, formatHeader, ownerHeader, completed, checkmark, summary, reload, scroll, hint, apply].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let inset: CGFloat = bounds.width < 440 ? 14 : 22
        let w = bounds.width - 2 * inset
        let groupWidth: CGFloat = w < 420 ? 122 : 148
        groups.frame = NSRect(x: inset, y: 1, width: groupWidth, height: 30)
        reload.frame = NSRect(x: inset + w - 74, y: 4, width: 74, height: 25)
        summary.frame = NSRect(x: groups.frame.maxX + 8, y: 8, width: w - groupWidth - 90, height: 19)
        scroll.frame = NSRect(x: inset, y: 65, width: w, height: max(72, bounds.height - 121))
        table.tableColumns.first?.width = scroll.contentSize.width
        let cell = rows.isEmpty ? scroll.contentView.bounds : table.frameOfCell(atColumn: 0, row: 0)
        all.frame = NSRect(x: inset + cell.minX + 6, y: 39, width: 136, height: 23)
        formatHeader.frame = NSRect(x: inset + cell.minX + 6, y: 42, width: 136, height: 19)
        ownerHeader.frame = NSRect(x: inset + cell.minX + FormatRow.ownerOffset(cell.width),
                                   y: 42, width: 134, height: 19)
        hint.frame = NSRect(x: inset, y: bounds.height - 36, width: w - 146, height: 18)
        apply.frame = NSRect(x: inset + w - 140, y: bounds.height - 44, width: 140, height: 32)
        let labelWidth = ceil(completed.intrinsicContentSize.width)
        completed.frame = NSRect(x: inset + w - labelWidth - 2, y: hint.frame.minY, width: labelWidth, height: 18)
        checkmark.frame = NSRect(x: completed.frame.minX - 23, y: hint.frame.minY - 1, width: 19, height: 19)
    }

    func focus() {
        window?.makeFirstResponder(table)
        if !rows.isEmpty && table.selectedRow < 0 {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }

    @objc func refresh() {
        guard !busy else { return }
        rows = MediaFormat.list(kind).map(service.read)
        let remaining = available
        // Initialize each category once. Refreshing after a consent dialog must
        // never reselect a format the user explicitly excluded.
        selection.checked.formIntersection(remaining)
        selection.failures = selection.failures.filter { remaining.contains($0.key) }
        table.reloadData()
        updateButtons()
    }

    private func updateButtons() {
        let remaining = available
        let checked = selection.checked
        let count = rows.filter(\.isDefault).count
        let supported = count + remaining.count
        let skipped = rows.count - supported
        let complete = supported > 0 && remaining.isEmpty
        let stopping = request?.isCancelled == true
        summary.stringValue = "已设为默认 \(count) / \(supported)"
        groups.isEnabled = !busy
        completed.stringValue = "已是默认\(kind.title)播放器"
        completed.isHidden = !complete
        checkmark.isHidden = !complete
        all.title = "全选\(kind.title)"
        all.isHidden = remaining.isEmpty
        formatHeader.isHidden = !all.isHidden
        formatHeader.stringValue = "\(kind.title)格式"
        all.state = checked.isEmpty ? .off : checked == remaining ? .on : .mixed
        all.isEnabled = !remaining.isEmpty && !busy
        needsLayout = true
        reload.isEnabled = !busy
        apply.isHidden = complete
        apply.isEnabled = busy ? !stopping : !checked.isEmpty
        apply.bezelColor = busy ? nil : .controlAccentColor
        apply.toolTip = busy ? "保留已完成的更改并停止后续设置 (Esc)" : "只更改勾选的\(kind.title)格式 (⌘↩)"
        apply.title = "一键设为默认"
        if busy {
            apply.title = stopping ? "正在停止…" : "停止后续设置"
            hint.stringValue = stopping ? "正在等待当前操作结束…" : "请留意 macOS 的确认提示。"
        } else if supported == 0 {
            hint.stringValue = "没有可设置的\(kind.title)格式。"
        } else if complete {
            hint.stringValue = skipped == 0 ? "在访达中双击即可用 LznPlayer 打开。" : "已跳过 \(skipped) 项类型不明确的格式。"
        } else if selection.stopped && !checked.isEmpty {
            apply.title = "继续设置"
            hint.stringValue = "已停止，还剩 \(checked.count) 项\(kind.title)格式。"
        } else if !checked.isEmpty && checked.isSubset(of: selection.failures.keys) {
            apply.title = "重试未设置项"
            hint.stringValue = "\(checked.count) 项未生效，移到警告图标上查看原因。"
        } else if checked.isEmpty {
            hint.stringValue = selection.applied ? "所选格式已默认使用 LznPlayer。" : "勾选要用 LznPlayer 打开的\(kind.title)格式。"
        } else {
            hint.stringValue = "已选 \(checked.count) 项\(kind.title)格式，系统可能逐项确认。"
        }
        hint.toolTip = hint.stringValue + "  ← → 切换类别，↑ ↓ 移动，空格勾选，⌘A 全选，⌘↩ 应用。"
    }

    @objc private func switchGroup() {
        guard !busy, let next = MediaFormat.Kind(rawValue: groups.selectedSegment), next != kind else { return }
        kind = next
        refresh()
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        table.scrollRowToVisible(0)
        focus()
    }

    private func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if modifiers == .command {
            if event.keyCode == 36 || event.keyCode == 76 {
                if !busy && !event.isARepeat { applySelection() }
                return true
            }
            if event.charactersIgnoringModifiers == "a" && !busy {
                if !event.isARepeat { toggleAll() }
                return true
            }
        }
        guard modifiers.isEmpty else { return false }
        if event.keyCode == 53 && busy { stop(); return true }
        if event.keyCode == 125 || event.keyCode == 126 {
            let next = min(rows.count - 1, max(0, table.selectedRow + (event.keyCode == 125 ? 1 : -1)))
            guard next >= 0 else { return true }
            table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
            table.scrollRowToVisible(next)
            return true
        }
        if event.keyCode == 49 {
            if !event.isARepeat { toggle(table.selectedRow) }
            return true
        }
        if event.keyCode == 123 || event.keyCode == 124 {
            if !busy {
                groups.selectedSegment = event.keyCode == 123 ? 0 : 1
                switchGroup()
            }
            return true
        }
        return false
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("mediaFormat")
        let cell = tableView.makeView(withIdentifier: id, owner: self) as? FormatRow ?? FormatRow(frame: .zero)
        cell.identifier = id
        let item = rows[row]
        cell.toggle.title = item.format.title
        cell.toggle.isHidden = !item.available
        cell.fixed.isHidden = item.available
        cell.fixed.stringValue = item.format.title
        cell.toggle.target = self
        cell.toggle.action = #selector(toggled(_:))
        cell.toggle.tag = row
        cell.toggle.state = selection.checked.contains(item.format.id) ? .on : .off
        cell.toggle.isEnabled = item.available && !busy
        cell.owner.stringValue = item.name
        cell.appIcon.image = item.owner.map { NSWorkspace.shared.icon(forFile: $0.path) }
        let error = selection.failures[item.format.id]
        if item.isDefault {
            cell.stateIcon.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "已是默认播放器")
        } else if item.format.type == nil || error != nil {
            cell.stateIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: error ?? item.name)
        } else {
            cell.stateIcon.image = nil
        }
        cell.stateIcon.contentTintColor = item.isDefault ? .systemGreen : .systemOrange
        cell.stateIcon.toolTip = error
        cell.toolTip = error ?? item.owner?.path ?? item.name
        cell.toggle.setAccessibilityLabel("\(item.format.title)，当前默认应用 \(item.name)")
        cell.needsLayout = true
        return cell
    }

    @objc private func toggled(_ sender: NSButton) { toggle(sender.tag) }

    private func toggle(_ row: Int) {
        guard !busy, rows.indices.contains(row), rows[row].available else { return }
        let id = rows[row].format.id
        selection.checked.formSymmetricDifference([id])
        selection.stopped = false
        selection.applied = false
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
        updateButtons()
    }

    @objc private func toggleAll() {
        guard !busy else { return }
        let remaining = available
        selection.checked = selection.checked == remaining ? [] : remaining
        selection.stopped = false
        selection.applied = false
        table.reloadData()
        updateButtons()
    }

    @objc private func applySelection() {
        if busy { stop(); return }
        let checked = selection.checked
        start(rows.filter { checked.contains($0.format.id) && $0.available }.map(\.format))
    }

    func stop() {
        guard let request else { return }
        request.cancel()
        updateButtons()
    }

    private func start(_ formats: [MediaFormat]) {
        guard !busy, !formats.isEmpty else { return }
        let location = Bundle.main.bundleURL
        if location.path.contains("/AppTranslocation/") ||
            (try? location.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true {
            hint.stringValue = "请先将播放器移到「应用程序」再试。"
            return
        }
        request = Task { [weak self] in
            guard let self else { return }
            var index = 0
            let result = await service.apply(formats) { format in
                index += 1
                self.summary.stringValue = "设置 \(format.title)  \(index) / \(formats.count)"
            }
            request = nil
            selection.failures = result.failures
            selection.stopped = result.stopped
            selection.applied = !result.stopped && result.failures.isEmpty
            refresh()
            if let firstFailure = rows.firstIndex(where: { self.selection.failures[$0.format.id] != nil }) {
                table.scrollRowToVisible(firstFailure)
            }
        }
        updateButtons()
        table.reloadData()
    }
}
