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
        let x = max(146, round(bounds.width * 0.40))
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
    private let all = NSButton(title: "", target: nil, action: nil)
    private let completed = NSTextField(labelWithString: "")
    private let checkmark = NSImageView()
    private let summary = NSTextField(labelWithString: "")
    private let reload = NSButton(title: "刷新", target: nil, action: nil)
    private let scroll = NSScrollView()
    private let table = FormatTable()
    private let hint = NSTextField(labelWithString: "")
    private let apply = NSButton(title: "应用所选", target: nil, action: nil)
    private var kind = MediaFormat.Kind.video
    private var rows: [MediaAssociations.Status] = []
    private var checked = Set<String>()
    private var failures: [String: String] = [:]
    private var request: Task<Void, Never>?
    private var busy: Bool { request != nil }
    override var isFlipped: Bool { true }

    init(service: MediaAssociations? = nil) {
        self.service = service ?? MediaAssociations()
        super.init(frame: .zero)
        groups.selectedSegment = 0
        groups.target = self
        groups.action = #selector(switchGroup)
        all.target = self
        all.action = #selector(applyAll)
        all.bezelColor = .controlAccentColor
        all.toolTip = "只更改本类尚未关联的媒体类型。macOS 可能逐项请求确认。"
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
        apply.toolTip = "只更改勾选的格式 (⌘↩)"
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
        [groups, all, completed, checkmark, summary, reload, scroll, hint, apply].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let inset: CGFloat = bounds.width < 440 ? 14 : 22
        let w = bounds.width - 2 * inset
        groups.frame = NSRect(x: inset, y: 3, width: 148, height: 30)
        all.frame = NSRect(x: inset + w - 176, y: 2, width: 176, height: 32)
        let labelWidth = ceil(completed.intrinsicContentSize.width)
        completed.frame = NSRect(x: inset + w - labelWidth - 2, y: 9, width: labelWidth, height: 18)
        checkmark.frame = NSRect(x: completed.frame.minX - 23, y: 8, width: 19, height: 19)
        summary.frame = NSRect(x: inset, y: 42, width: w - 78, height: 19)
        reload.frame = NSRect(x: inset + w - 74, y: 38, width: 74, height: 25)
        scroll.frame = NSRect(x: inset, y: 68, width: w, height: max(72, bounds.height - 122))
        table.tableColumns.first?.width = scroll.contentSize.width
        hint.frame = NSRect(x: inset, y: bounds.height - 35, width: w - 146, height: 18)
        apply.frame = NSRect(x: inset + w - 140, y: bounds.height - 43, width: 140, height: 32)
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
        checked.formIntersection(rows.filter(\.available).map { $0.format.id })
        failures = failures.filter { id, _ in rows.contains { $0.available && $0.format.id == id } }
        table.reloadData()
        updateButtons()
    }

    private func updateButtons() {
        let available = rows.contains(where: \.available)
        let count = rows.filter(\.isDefault).reduce(0) { $0 + $1.format.extensions.count }
        summary.stringValue = "\(count) / \(kind.extensions.count) 个格式已使用 LznPlayer"
        summary.toolTip = "右侧为当前默认应用。同一行中的扩展名共享一个系统类型。"
        groups.isEnabled = !busy
        let complete = count == kind.extensions.count
        completed.stringValue = "已是默认\(kind.title)播放器"
        completed.isHidden = !complete
        checkmark.isHidden = !complete
        all.isHidden = complete
        all.title = "设为默认\(kind.title)播放器"
        all.isEnabled = available && !busy
        needsLayout = true
        reload.isEnabled = !busy
        apply.title = busy ? "停止后续设置" : checked.isEmpty ? "应用所选" : "应用所选 (\(checked.count))"
        apply.isEnabled = busy || !checked.isEmpty
        hint.stringValue = "← → 分类   空格勾选   ⌘A 全选   ⌘↩ 应用"
        hint.toolTip = "用 ↑ ↓ 移动，空格勾选，⌘A 选择未关联的格式，⌘↩ 应用。"
    }

    @objc private func switchGroup() {
        guard !busy, let next = MediaFormat.Kind(rawValue: groups.selectedSegment), next != kind else { return }
        kind = next
        checked.removeAll()
        failures.removeAll()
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
                let available = Set(rows.filter(\.available).map { $0.format.id })
                checked = checked == available ? [] : available
                table.reloadData()
                updateButtons()
                return true
            }
        }
        guard modifiers.isEmpty else { return false }
        if event.keyCode == 53 && busy { request?.cancel(); return true }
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
        cell.toggle.state = checked.contains(item.format.id) ? .on : .off
        cell.toggle.isEnabled = item.available && !busy
        cell.owner.stringValue = item.name
        cell.appIcon.image = item.owner.map { NSWorkspace.shared.icon(forFile: $0.path) }
        let error = failures[item.format.id]
        if item.isDefault {
            cell.stateIcon.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "已是默认播放器")
        } else if item.format.type == nil || error != nil {
            cell.stateIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: error ?? item.name)
        } else {
            cell.stateIcon.image = nil
        }
        cell.stateIcon.contentTintColor = item.isDefault ? .systemGreen : .systemOrange
        cell.toolTip = error ?? item.owner?.path ?? item.name
        cell.toggle.setAccessibilityLabel("\(item.format.title)，当前默认应用 \(item.name)")
        cell.needsLayout = true
        return cell
    }

    @objc private func toggled(_ sender: NSButton) { toggle(sender.tag) }

    private func toggle(_ row: Int) {
        guard !busy, rows.indices.contains(row), rows[row].available else { return }
        let id = rows[row].format.id
        if !checked.insert(id).inserted { checked.remove(id) }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
        updateButtons()
    }

    @objc private func applyAll() { start(rows.filter(\.available).map(\.format)) }

    @objc private func applySelection() {
        if busy { request?.cancel(); return }
        start(rows.filter { checked.contains($0.format.id) && $0.available }.map(\.format))
    }

    func stop() { request?.cancel() }

    private func start(_ formats: [MediaFormat]) {
        guard !busy, !formats.isEmpty else { return }
        let location = Bundle.main.bundleURL
        if location.path.contains("/AppTranslocation/") ||
            (try? location.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true {
            hint.stringValue = "请先将播放器移到「应用程序」再试。"
            return
        }
        failures.removeAll()
        request = Task { [weak self] in
            guard let self else { return }
            var index = 0
            let result = await service.apply(formats) { format in
                index += 1
                self.summary.stringValue = "正在设置 \(format.title)（\(index)/\(formats.count)）"
                self.hint.stringValue = "如有系统提示，请确认更改。"
            }
            request = nil
            failures = result.failures
            refresh()
            if result.stopped {
                hint.stringValue = "已停止，已完成的更改会保留。"
            } else if failures.isEmpty {
                hint.stringValue = "已核对所选格式的默认应用。"
            } else {
                hint.stringValue = "\(failures.count) 项未成功，详情见列表。"
            }
            hint.toolTip = hint.stringValue
        }
        updateButtons()
        table.reloadData()
    }
}
