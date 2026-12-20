import AppKit

private final class AdvancedWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if flags == .command && key == "w" { performClose(nil); return true }
        if let editor = firstResponder as? NSTextView {
            // A text field in the panel owns Undo, even while the player has
            // a Command-Z shortcut for returning to a previous seek position.
            if flags == .command {
                switch key {
                case "a": editor.selectAll(nil)
                case "c": editor.copy(nil)
                case "v": editor.paste(nil)
                case "x": editor.cut(nil)
                case "z": editor.undoManager?.undo()
                default: return super.performKeyEquivalent(with: event)
                }
                return true
            }
            if flags == [.shift, .command] && key == "z" { editor.undoManager?.redo(); return true }
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class AdvancedSidebarCell: NSTableCellView {
    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")

    init(_ section: AdvancedSection) {
        super.init(frame: .zero)
        name.stringValue = section.title
        name.font = .systemFont(ofSize: 13, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        name.setAccessibilityLabel(section.title)
        icon.symbolConfiguration = .init(pointSize: 15, weight: .medium)
        icon.image = NSImage(systemSymbolName: section.symbol, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        icon.contentTintColor = .controlAccentColor
        toolTip = section.title
        addSubview(icon)
        addSubview(name)
        imageView = icon
        textField = name
    }

    required init?(coder: NSCoder) { fatalError() }
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            icon.contentTintColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .controlAccentColor
        }
    }

    override func layout() {
        super.layout()
        icon.frame = NSRect(x: 5, y: round(bounds.midY) - 10, width: 21, height: 20)
        name.frame = NSRect(x: 34, y: round(bounds.midY) - 9, width: max(1, bounds.width - 36), height: 19)
    }
}

private final class AdvancedBody: NSView {
    let sidebar = NSVisualEffectView()
    let navigation = NSScrollView()
    let table = NSTableView()
    let divider = NSBox()
    let title = NSTextField(labelWithString: "")
    let reset = NSButton(title: "恢复本页默认", target: nil, action: nil)
    let pages = NSScrollView()
    private(set) var associations: DefaultPlayerPage?

    func showAssociations(_ active: Bool) {
        if !active { associations?.stop() }
        if active && associations == nil {
            let page = DefaultPlayerPage()
            page.frame = pages.frame
            addSubview(page)
            associations = page
        }
        pages.isHidden = active
        associations?.isHidden = !active
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.state = .followsWindowActiveState
        sidebar.addSubview(navigation)
        navigation.drawsBackground = false
        navigation.hasVerticalScroller = true
        navigation.autohidesScrollers = true
        table.headerView = nil
        table.addTableColumn(NSTableColumn(identifier: .init("sections")))
        table.style = .sourceList
        table.backgroundColor = .clear
        table.rowHeight = 33
        table.intercellSpacing = NSSize(width: 0, height: 3)
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = false
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.setAccessibilityLabel("设置分类")
        navigation.documentView = table
        divider.boxType = .separator
        title.font = .systemFont(ofSize: 21, weight: .semibold)
        reset.image = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: nil)
        reset.imagePosition = .imageLeading
        reset.imageHugsTitle = true
        pages.drawsBackground = false
        pages.hasVerticalScroller = true
        pages.autohidesScrollers = true
        [sidebar, divider, title, reset, pages].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let width = bounds.width
        let height = bounds.height
        let side: CGFloat = min(190, max(158, round(width * 0.235)))
        let gutter: CGFloat = width - side < 440 ? 14 : 22
        sidebar.frame = NSRect(x: 0, y: 0, width: side, height: height)
        navigation.frame = sidebar.bounds.insetBy(dx: 0, dy: 11)
        divider.frame = NSRect(x: side, y: 0, width: 1, height: height)
        title.frame = NSRect(x: side + gutter + 2, y: height - 44, width: width - side - gutter - 166, height: 29)
        reset.frame = NSRect(x: width - gutter - 125, y: height - 46, width: 130, height: 31)
        pages.frame = NSRect(x: side + 1, y: 0, width: width - side - 1, height: height - 56)
        associations?.frame = pages.frame
        (pages.documentView as? AdvancedPage)?.fit(width: pages.contentSize.width)
    }
}

/// A modeless panel attached to the app's controls. The owner supplies the
/// currently available settings, including dynamic commands and readouts.
final class AdvancedPanel: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private let defaults: UserDefaults
    private let getSections: () -> [AdvancedSection]
    private let changed: (String) -> Void
    private let body: AdvancedBody
    private var sections: [AdvancedSection] = []
    private var activeID: String?
    private var positions: [String: CGFloat] = [:]
    private var updating = false
    private var trackingSlider = false
    private var refreshQueued = false

    static func register(sections: [AdvancedSection], defaults: UserDefaults = .standard) {
        var values: [String: Any] = [:]
        for section in sections { values.merge(section.initialValues) { _, new in new } }
        defaults.register(defaults: values)
    }

    init(defaults: UserDefaults = .standard, sections: @escaping () -> [AdvancedSection],
         onChange: @escaping (String) -> Void) {
        self.defaults = defaults
        self.getSections = sections
        self.changed = onChange
        let screen = NSApp.mainWindow?.screen ?? NSScreen.main
        let available = screen?.visibleFrame.size ?? NSSize(width: 800, height: 640)
        let size = NSSize(width: min(748, available.width - 32), height: min(536, available.height - 70))
        let rect = NSRect(origin: .zero, size: size)
        body = AdvancedBody(frame: rect)
        let panel = AdvancedWindow(contentRect: rect, styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                   backing: .buffered, defer: false)
        super.init(window: panel)
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.title = "进阶设置"
        panel.contentView = body
        panel.contentMinSize = NSSize(width: min(size.width, 570), height: min(size.height, 320))
        panel.contentMaxSize = NSSize(width: 1000, height: 1000)
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.center()
        body.table.delegate = self
        body.table.dataSource = self
        body.reset.target = self
        body.reset.action = #selector(resetPage)
        body.needsLayout = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(page: String? = nil) {
        PlayerWindow.prepareSettingsWindow(window)
        if window?.isVisible == false, let screen = NSApp.mainWindow?.screen, let window {
            let visible = screen.visibleFrame
            let frame = window.frame
            let target = NSRect(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2,
                                width: frame.width, height: frame.height)
            window.setFrame(window.constrainFrameRect(target.integral, to: screen), display: false)
        }
        reload(selecting: page ?? activeID)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        if activeID == "associations" { body.associations?.focus() }
    }

    func refresh() {
        guard window?.isVisible == true, activeID != "associations", !trackingSlider, !updating else { return }
        reload(selecting: activeID)
    }

    func isVisible(page: String) -> Bool {
        activeID == page && window?.occlusionState.contains(.visible) == true
    }

    func updateInfo(_ key: String, text: String) {
        guard !updating, !trackingSlider else { return }
        (body.pages.documentView as? AdvancedPage)?.updateInfo(key, text: text)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { sections.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        AdvancedSidebarCell(sections[row])
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = body.table.selectedRow
        guard !updating, sections.indices.contains(row), sections[row].id != activeID else { return }
        reload(selecting: sections[row].id)
    }

    private func reload(selecting id: String?) {
        guard !updating, !trackingSlider else { return }
        updating = true
        defer { updating = false }
        window?.makeFirstResponder(nil)
        if let activeID, activeID != "associations" { positions[activeID] = body.pages.contentView.bounds.minY }
        sections = getSections()
        Self.register(sections: sections, defaults: defaults)
        body.layoutSubtreeIfNeeded()
        body.table.reloadData()
        guard !sections.isEmpty else {
            body.pages.documentView = nil
            body.title.stringValue = ""
            body.reset.isHidden = true
            return
        }
        let index = sections.firstIndex { $0.id == id } ?? 0
        body.table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        body.table.scrollRowToVisible(index)
        let section = sections[index]
        activeID = section.id
        body.title.stringValue = section.title
        body.reset.isHidden = section.initialValues.isEmpty
        body.showAssociations(section.id == "associations")
        if section.id == "associations" {
            body.associations?.refresh()
            body.associations?.focus()
            return
        }
        let page = AdvancedPage(section: section, defaults: defaults, commit: { [weak self] key, value in
            self?.commit(key, value)
        }, tracking: { [weak self] dragging in
            self?.trackingSlider = dragging
            if !dragging { self?.queueRefresh() }
        })
        page.fit(width: body.pages.contentSize.width)
        body.pages.documentView = page
        // A legacy always-visible scrollbar can reduce the viewport width.
        page.fit(width: body.pages.contentSize.width)
        body.pages.contentView.scroll(to: NSPoint(x: 0, y: max(0, positions[section.id] ?? 0)))
        body.pages.reflectScrolledClipView(body.pages.contentView)
    }

    private func commit(_ key: String, _ value: Any?) {
        if let value {
            if let old = defaults.object(forKey: key) as? NSObject, old.isEqual(value) { return }
            defaults.set(value, forKey: key)
        }
        changed(key)
        if !trackingSlider && !updating { queueRefresh() }
    }

    private func queueRefresh() {
        guard !refreshQueued else { return }
        refreshQueued = true
        // Let AppKit finish tracking buttons, popups and sliders before
        // replacing rows whose enabled state may depend on the new value.
        DispatchQueue.main.async { [weak self] in
            self?.refreshQueued = false
            self?.refresh()
        }
    }

    @objc private func resetPage() {
        guard let window, let current = sections.first(where: { $0.id == activeID }) else { return }
        let alert = NSAlert()
        alert.messageText = "恢复「\(current.title)」的默认设置？"
        alert.informativeText = "只会重置本页保存的选项。"
        alert.addButton(withTitle: "恢复默认")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            for key in current.initialValues.keys { self.defaults.removeObject(forKey: key) }
            self.changed("reset." + current.id)
            self.refresh()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if activeID == "associations" { body.associations?.refresh() }
    }

    func windowWillClose(_ notification: Notification) {
        body.associations?.stop()
        window?.makeFirstResponder(nil)
    }
}
