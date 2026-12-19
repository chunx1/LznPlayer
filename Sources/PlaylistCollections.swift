import AppKit

extension PlaylistPanel {
    @objc func promptSavePlaylist() {
        guard let library, !library.items.isEmpty else {
            showNotice("请先添加媒体文件")
            return
        }
        promptForName(renaming: nil)
    }

    func openPlaylist(named name: String) {
        guard let library, library.openPlaylist(named: name) else {
            showNotice("无法读取这个播放列表")
            return
        }
        endSearch()
        refresh(library)
        onOpenPlaylist?()
    }

    @objc func managePlaylists() {
        guard let window, let library else { return }
        let names = library.playlistNames
        guard !names.isEmpty else {
            showNotice("还没有保存的播放列表", detail: "在播放列表中右键选择“保存当前列表”即可命名并保存。")
            return
        }
        let alert = NSAlert()
        alert.messageText = "管理播放列表"
        alert.informativeText = "打开已保存的列表会替换当前队列。"
        let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 280, height: 28), pullsDown: false)
        picker.addItems(withTitles: names)
        picker.selectItem(at: 0)
        picker.setAccessibilityLabel("已保存的播放列表")
        alert.accessoryView = picker
        alert.addButton(withTitle: "打开")
        alert.addButton(withTitle: "重命名…")
        alert.addButton(withTitle: "删除…").hasDestructiveAction = true
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, let name = picker.titleOfSelectedItem else { return }
            switch response {
            case .alertFirstButtonReturn: self.openPlaylist(named: name)
            case .alertSecondButtonReturn: self.promptForName(renaming: name)
            case .alertThirdButtonReturn: self.confirmDelete(name)
            default: break
            }
        }
    }

    private func promptForName(renaming old: String?) {
        guard let window, let library else { return }
        let privateCopy = library.containsPrivateItems
        let alert = NSAlert()
        alert.messageText = old == nil ? "保存当前列表" : "重命名播放列表"
        if old == nil {
            alert.informativeText = privateCopy
                ? "当前列表含无痕播放内容。保存后，文件路径和顺序会保留在本机，清除播放记忆不会删除此副本。"
                : "将全部 \(library.items.count) 个项目和当前顺序保存到本机。手动保存的副本不随播放记忆清除。"
        }
        let field = NSTextField(string: old ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 26)
        field.placeholderString = "列表名称"
        field.setAccessibilityLabel("播放列表名称")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: old != nil ? "重命名" : (privateCopy ? "仍然保存" : "保存"))
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { self.showNotice("列表名称不能为空"); return }
            if let old {
                if old != name && !library.renamePlaylist(old, to: name) {
                    self.showNotice("无法重命名，请使用其他名称")
                }
            } else if library.playlistNames.contains(name) {
                self.confirmOverwrite(name, allowPrivate: privateCopy)
            } else if !library.savePlaylist(named: name, allowPrivate: privateCopy) {
                self.showNotice("播放列表未保存")
            }
        }
    }

    private func confirmOverwrite(_ name: String, allowPrivate: Bool) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "替换已保存的“\(name)”？"
        alert.informativeText = "旧的播放列表会被覆盖，原始媒体文件不受影响。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "替换").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertSecondButtonReturn, let library = self.library else { return }
            if !library.savePlaylist(named: name, overwrite: true, allowPrivate: allowPrivate) {
                self.showNotice("播放列表未保存")
            }
        }
    }

    private func confirmDelete(_ name: String) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "删除已保存的“\(name)”？"
        alert.informativeText = "当前队列和原始媒体文件不受影响。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "删除").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertSecondButtonReturn { self?.library?.deletePlaylist(named: name) }
        }
    }

    private func showNotice(_ title: String, detail: String = "") {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "好")
        alert.beginSheetModal(for: window)
    }
}
