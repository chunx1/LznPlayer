import AppKit

/// Verify the selected file's identity again immediately before moving it.
struct PlaylistTrashRequest: Equatable {
    let file: URL
    private let version: String

    init?(_ file: URL) {
        guard MediaLibrary.isMedia(file),
              let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let version = MotThumbnail.fileVersion(file) else { return nil }
        self.file = file
        self.version = version
    }
}

extension PlayerController {
    private func canTrashSource(_ file: URL) -> Bool {
        guard !terminationPending, library.items.contains(file) else { return false }
        guard !rotationSaves.contains(file), markerExportSource != file else {
            ui.show("文件正在保存旋转或导出片段，请稍后重试", seconds: 3)
            return false
        }
        return true
    }

    @discardableResult
    func trashPlaylistSource(_ request: PlaylistTrashRequest?) -> URL? {
        guard window.attachedSheet == nil else { return nil }
        guard let request else {
            ui.show("无法访问源文件，请检查文件位置和权限", seconds: 3)
            return nil
        }
        let file = request.file
        guard canTrashSource(file), let index = library.items.firstIndex(of: file) else { return nil }
        guard request == PlaylistTrashRequest(file) else {
            ui.show("源文件已更改或移走，已取消删除", seconds: 3)
            return nil
        }
        var destination: NSURL?
        do {
            try FileManager.default.trashItem(at: file, resultingItemURL: &destination)
        } catch {
            // A volume without a Trash must never fall back to permanent removal.
            ui.show("无法移到废纸篓，已保留列表项。请检查磁盘和文件权限。", seconds: 4)
            return nil
        }
        // Changing playback usually writes rotation back to disk. Leave the
        // recoverable original untouched and close all its tabs in one pass.
        if videoRotation?.file == file { videoRotation = nil }
        invalidateFileScans()
        removePlaylistItem(index)
        library.removeFromRecent(file)
        updateRecent()
        return destination as URL?
    }
}
