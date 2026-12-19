import AppKit

private final class BindingList: NSView {
    var page = 0
    override var isFlipped: Bool { true }
}

/// A non-modal editor. Recording only observes events in this window and
/// stops immediately on mouse down, focus loss, cancellation or assignment.
final class PreferencesController: NSWindowController, NSWindowDelegate {
    private let defaults: UserDefaults
    private let bindings: InputBindings
    private let changed: (String) -> Void
    private let sections = NSSegmentedControl(labels: ["键盘快捷键", "鼠标与触控板"],
                                              trackingMode: .selectOne, target: nil, action: nil)
    private let list = NSScrollView()
    private let hint = NSTextField(labelWithString: "")
    private let restore = NSButton(title: "恢复默认", target: nil, action: nil)
    private let width: CGFloat = 536
    private var recording: Any?
    private var keyButtons: [NSButton: (PlayerAction, Int)] = [:]
    private var keyboard: Bool { sections.selectedSegment == 0 }
    private var lastPosition: [Int: CGFloat] = [:]

    init(defaults: UserDefaults = .standard, bindings: InputBindings, onChange: @escaping (String) -> Void) {
        self.defaults = defaults
        self.bindings = bindings
        changed = onChange
        let rect = NSRect(x: 0, y: 0, width: width, height: 558)
        let panel = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable],
                             backing: .buffered, defer: false)
        super.init(window: panel)
        panel.title = "快捷键与鼠标"
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.center()
        guard let root = panel.contentView else { return }
        sections.target = self
        sections.action = #selector(changeSection)
        sections.selectedSegment = 0
        sections.setWidth(122, forSegment: 0)
        sections.setWidth(122, forSegment: 1)
        sections.sizeToFit()
        sections.setFrameOrigin(NSPoint(x: round((width - sections.frame.width) / 2), y: 514))
        root.addSubview(sections)
        list.frame = NSRect(x: 18, y: 56, width: width - 36, height: 444)
        list.hasVerticalScroller = true
        list.autohidesScrollers = true
        list.backgroundColor = .controlBackgroundColor
        list.wantsLayer = true
        list.layer?.cornerRadius = 11
        list.layer?.masksToBounds = true
        root.addSubview(list)
        hint.frame = NSRect(x: 19, y: 18, width: 362, height: 18)
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        root.addSubview(hint)
        restore.frame = NSRect(x: width - 131, y: 11, width: 118, height: 32)
        restore.target = self
        restore.action = #selector(resetSection)
        root.addSubview(restore)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(section: String? = nil) {
        PlayerWindow.prepareSettingsWindow(window)
        if let section { sections.selectedSegment = section == "mouse" ? 1 : 0 }
        refresh()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func refresh() {
        guard isWindowLoaded else { return }
        if let old = list.documentView as? BindingList { lastPosition[old.page] = list.contentView.bounds.minY }
        cancelRecording()
        keyButtons.removeAll()
        let content = BindingList()
        let page = sections.selectedSegment
        content.page = page
        let rowWidth = list.bounds.width - 16
        var y: CGFloat = 8

        func title(_ string: String, header: Bool = false) {
            let label = NSTextField(labelWithString: string)
            label.font = .systemFont(ofSize: header ? 12 : 13, weight: header ? .semibold : .regular)
            label.textColor = header ? .secondaryLabelColor : .labelColor
            label.frame = NSRect(x: 17, y: y + 8, width: 210, height: 19)
            content.addSubview(label)
        }
        func header(_ name: String) {
            if y > 8 {
                let line = NSBox()
                line.boxType = .separator
                line.frame = NSRect(x: 16, y: y + 4, width: rowWidth - 28, height: 1)
                content.addSubview(line)
                y += 10
            }
            title(name, header: true)
            y += 28
        }
        func addPopup(_ popup: NSPopUpButton, _ name: String, tag: Int,
                      selected: String, action: Selector) {
            title(name)
            popup.tag = tag
            popup.selectItem(withTitle: selected)
            popup.target = self
            popup.action = action
            popup.frame = NSRect(x: rowWidth - 248, y: y + 2, width: 246, height: 28)
            popup.setAccessibilityLabel(name)
            content.addSubview(popup)
            y += 34
        }

        if keyboard {
            for (name, actions) in PlayerAction.groups {
                header(name)
                for action in actions {
                    title(action.title)
                    let chords = bindings.chords(for: action)
                    for slot in 0...1 {
                        let key = chords.indices.contains(slot) ? chords[slot].label : ""
                        let button = NSButton(title: key.isEmpty ? (slot == 0 ? "设置" : "＋") : key,
                                              target: self, action: #selector(record(_:)))
                        button.frame = NSRect(x: rowWidth - 248 + CGFloat(slot) * 124, y: y,
                                              width: 122, height: 32)
                        button.font = .systemFont(ofSize: 12, weight: .medium)
                        button.contentTintColor = key.isEmpty ? .secondaryLabelColor : .labelColor
                        button.toolTip = "点按后输入快捷键，按 Delete 移除"
                        button.setAccessibilityLabel(action.title + (slot == 0 ? "快捷键" : "备用快捷键"))
                        keyButtons[button] = (action, slot)
                        content.addSubview(button)
                    }
                    y += 34
                }
            }
        } else {
            header("播放画面中的鼠标按键")
            for (index, input) in MouseInput.allCases.enumerated() {
                let popup = NSPopUpButton()
                popup.addItem(withTitle: PlayerAction.none.title)
                for (_, actions) in PlayerAction.groups {
                    popup.menu?.addItem(.separator())
                    for action in actions { popup.addItem(withTitle: action.title) }
                }
                addPopup(popup, input.title, tag: index, selected: bindings.action(for: input).title,
                         action: #selector(updateMouse(_:)))
            }
            for (index, input) in ScrollInput.allCases.enumerated() {
                if input == .wheel { header("滚轮") }
                if input == .trackpad { header("触控板") }
                let popup = NSPopUpButton()
                popup.addItems(withTitles: ScrollAction.allCases.map(\.title))
                addPopup(popup, input.title, tag: index, selected: bindings.scroll(input).title,
                         action: #selector(updateScroll(_:)))
                if input == .horizontalWheel {
                    let natural = NSButton(checkboxWithTitle: "鼠标滚轮跟随系统滚动方向", target: self,
                                           action: #selector(updateNatural(_:)))
                    natural.state = defaults.bool(forKey: "naturalWheel") ? .on : .off
                    natural.frame = NSRect(x: 16, y: y + 4, width: rowWidth - 20, height: 24)
                    content.addSubview(natural)
                    y += 34
                }
            }
        }
        content.frame = NSRect(x: 0, y: 0, width: rowWidth, height: y + 9)
        list.documentView = content
        list.contentView.scroll(to: NSPoint(x: 0, y: lastPosition[page] ?? 0))
        list.reflectScrolledClipView(list.contentView)
        restore.title = keyboard ? "重置快捷键" : "重置鼠标"
        showHint()
    }

    @objc private func changeSection() { refresh() }

    private func showHint() {
        hint.textColor = .secondaryLabelColor
        hint.stringValue = keyboard ? "每个操作可设两个快捷键。录入时按 Delete 移除，Esc 取消。"
                                    : "双击顶部标签栏可切换全屏。侧键对应后退键和前进键。"
    }

    @objc private func updateMouse(_ sender: NSPopUpButton) {
        guard let action = PlayerAction.allCases.first(where: { $0.title == sender.titleOfSelectedItem }) else { return }
        bindings.setMouse(MouseInput.allCases[sender.tag], to: action)
        changed("bindings")
    }

    @objc private func updateScroll(_ sender: NSPopUpButton) {
        bindings.setScroll(ScrollInput.allCases[sender.tag], to: ScrollAction.allCases[sender.indexOfSelectedItem])
        changed("bindings")
    }

    @objc private func updateNatural(_ sender: NSButton) {
        defaults.set(sender.state == .on, forKey: "naturalWheel")
        changed("naturalWheel")
    }

    @objc private func record(_ button: NSButton) {
        guard let (action, slot) = keyButtons[button] else { return }
        cancelRecording()
        hint.stringValue = "正在录入「\(action.title)」　按 Delete 移除，Esc 取消"
        hint.textColor = .controlAccentColor
        button.title = "请按键…"
        button.contentTintColor = .controlAccentColor
        recording = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) {
            [weak self] event in
            guard let self, self.window?.isKeyWindow == true else { return event }
            guard event.type == .keyDown else { self.cancelRecording(); return event }
            if !event.isARepeat { self.receive(event, for: action, slot: slot) }
            return nil
        }
    }

    private func cancelRecording() {
        guard let recording else { return }
        NSEvent.removeMonitor(recording)
        self.recording = nil
        for (button, (action, slot)) in keyButtons {
            let values = bindings.chords(for: action)
            button.title = values.indices.contains(slot) ? values[slot].label : (slot == 0 ? "设置" : "＋")
            button.contentTintColor = values.indices.contains(slot) ? .labelColor : .secondaryLabelColor
        }
        showHint()
    }

    private func receive(_ event: NSEvent, for action: PlayerAction, slot: Int) {
        if event.keyCode == 53 { cancelRecording(); return }
        let clear = event.keyCode == 51 || event.keyCode == 117
        let chord = clear ? nil : KeyChord(event)
        guard clear || chord != nil else { return }
        let result = bindings.assign(chord, to: action, slot: slot)
        switch result {
        case .assigned:
            cancelRecording()
            changed("bindings")
        case .reserved:
            hint.stringValue = "这是系统或窗口保留的快捷键，请换一个。"
            hint.textColor = .systemRed
        case .conflict(let previous):
            cancelRecording()
            guard let window, let chord else { return }
            let alert = NSAlert()
            alert.messageText = "「\(chord.label)」已用于「\(previous.title)」"
            alert.informativeText = "改为「\(action.title)」后，原操作将不再使用这个快捷键。"
            alert.addButton(withTitle: "改用新操作")
            alert.addButton(withTitle: "取消")
            alert.beginSheetModal(for: window) { [weak self] response in
                guard response == .alertFirstButtonReturn, let self else { return }
                self.bindings.assign(chord, to: action, slot: slot, replace: true)
                self.refresh()
                self.changed("bindings")
            }
        }
    }

    @objc private func resetSection() {
        guard let window else { return }
        let alert = NSAlert()
        let keys = keyboard
        alert.messageText = keys ? "恢复默认快捷键？" : "恢复默认鼠标与触控板设置？"
        alert.informativeText = "仅重置当前页，其他设置会保留。"
        alert.addButton(withTitle: "恢复默认")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            if keys { self.bindings.resetKeyboard() } else { self.bindings.resetMouse() }
            self.refresh()
            self.changed("bindings")
        }
    }

    func windowDidResignKey(_ notification: Notification) { cancelRecording() }
    func windowWillClose(_ notification: Notification) { cancelRecording() }
}
