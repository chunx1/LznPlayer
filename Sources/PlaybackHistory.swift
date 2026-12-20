import AppKit

extension PlayerController {
    func historyClearAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "清除播放记忆？"
        alert.informativeText = """
        将清除最近播放、播放进度、已播放标记和自动保存的列表。原始文件、手动另存的列表、素材标记和设置都会保留。

        仅清除记录会保留当前播放、标签页和列表。清空列表会同时停止播放、关闭所有标签页并返回首页。
        """
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "仅清除记录").hasDestructiveAction = true
        alert.addButton(withTitle: "清除记录并清空列表").hasDestructiveAction = true
        return alert
    }

    func confirmClearHistory() {
        guard window.attachedSheet == nil else { return }
        historyClearAlert().beginSheetModal(for: window) { [weak self] response in
            self?.handleHistoryChoice(response)
        }
    }

    func handleHistoryChoice(_ response: NSApplication.ModalResponse) {
        let clearQueue: Bool
        switch response {
        case .alertSecondButtonReturn: clearQueue = false
        case .alertThirdButtonReturn: clearQueue = true
        default: return
        }

        // Block both asynchronous imports and stop()'s final position save
        // before touching the running player. Neither may revive the history.
        invalidateFileScans()
        library.clearHistory(clearQueue: clearQueue)
        defaults.removeObject(forKey: "playlist.wasOpen")
        clearJumpHistory()
        if clearQueue {
            resetTabs()
            ui.playlist.discardQueuePreviews()
            ui.preview.hide(immediate: true)
            MotFrameReader.discardCachedFrames()
            shuffle = ShuffleQueue()
            stop()
            ui.filenameText.stringValue = ""
            ui.song.stringValue = ""
            time = 0
            duration = 0
            updateTime()
            ui.show("已清除记录并清空列表")
        } else {
            ui.playlist.refresh(library)
            updateRecent()
            refreshAdvanced()
            ui.show("已清除记录，保留当前播放和列表")
        }
    }
}
