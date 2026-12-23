import AppKit

/// A relative edit to one particular version of a movie. Never include the
/// source track's existing display matrix in the player's additional rotation.
struct VideoRotation {
    let file: URL
    private let originalVersion: String?
    var degrees = 0

    init(file: URL) {
        self.file = file
        // Snapshot before opening. A different file at this path later must
        // never receive an edit intended for the movie already in the decoder.
        if ["mp4", "mov", "m4v", "qt", "3gp", "3g2", "f4v"].contains(file.pathExtension.lowercased()) {
            originalVersion = MotThumbnail.fileVersion(file)
        } else {
            originalVersion = nil
        }
    }

    var canWrite: Bool { originalVersion != nil }
    var needsSave: Bool { degrees != 0 && canWrite }

    enum Failure: LocalizedError {
        case changed, unwritable, invalidCopy
        var errorDescription: String? {
            switch self {
            case .changed: return "原片已更改或移走。"
            case .unwritable: return "文件只读、存在多个硬链接或无法安全写入。"
            case .invalidCopy: return "临时副本校验未通过。"
            }
        }
    }

    func save() throws {
        guard needsSave else { return }
        let fm = FileManager.default
        let folder = file.deletingLastPathComponent()
        guard MotThumbnail.fileVersion(file) == originalVersion else { throw Failure.changed }
        let attributes = try fm.attributesOfItem(atPath: file.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.referenceCount] as? NSNumber)?.intValue == 1,
              fm.isWritableFile(atPath: file.path), fm.isWritableFile(atPath: folder.path)
        else { throw Failure.unwritable }

        // A private directory on the same volume makes the final rename atomic.
        // Clone on APFS. On other volumes copy the original, including Finder tags.
        let work = folder.appendingPathComponent(".lzn-rotate-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }
        let copy = work.appendingPathComponent("video." + file.pathExtension)
        if clonefile(file.path, copy.path, UInt32(CLONE_NOFOLLOW)) != 0 {
            try fm.copyItem(at: file, to: copy)
        }
        let copied = try fm.attributesOfItem(atPath: copy.path)
        guard copied[.type] as? FileAttributeType == .typeRegular,
              copied[.size] as? NSNumber == attributes[.size] as? NSNumber,
              copied[.posixPermissions] as? NSNumber == attributes[.posixPermissions] as? NSNumber,
              copied[.ownerAccountID] as? NSNumber == attributes[.ownerAccountID] as? NSNumber,
              MotThumbnail.fileVersion(file) == originalVersion else { throw Failure.invalidCopy }
        try MovieRotationMatrix.apply(clockwiseDegrees: degrees, to: copy)
        let updated = try fm.attributesOfItem(atPath: copy.path)
        guard updated[.size] as? NSNumber == attributes[.size] as? NSNumber else { throw Failure.invalidCopy }
        guard MotThumbnail.fileVersion(file) == originalVersion else { throw Failure.changed }
        guard rename(copy.path, file.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}

extension PlayerController {
    func updateRotationButton() {
        bar.rotate.isEnabled = loaded && !ui.audioOnly && videoRotation != nil
        let note = videoRotation?.canWrite == false ? "仅本次播放" : "离开视频时写回原文件"
        bar.rotate.setIcon("rotate.right", hint("顺时针旋转 90°，" + note, .rotate))
    }

    func rotate() {
        guard loaded, !ui.audioOnly, !terminationPending, var edit = videoRotation, edit.file == active else { return }
        edit.degrees = (edit.degrees + 90) % 360
        // mpv clears file-local options on unload. The outgoing video keeps
        // its final orientation until the next file actually replaces it.
        guard engine.setString("file-local-options/video-rotate", value: String(edit.degrees)) else {
            ui.show("无法旋转当前画面")
            return
        }
        videoRotation = edit
        bar.rotate.highlightedAction = edit.degrees != 0
        if edit.degrees == 0 {
            ui.show("已恢复原方向 · 不修改原片")
        } else {
            let note = edit.canWrite ? "离开时写回原片" : "仅本次播放，不修改原片"
            ui.show("顺时针 \(edit.degrees)° · \(note)", seconds: 2)
        }
    }

    /// Consume each edit just once, including on last-window close followed by quit.
    func finishVideoRotation() {
        let edit = videoRotation
        videoRotation = nil
        bar.rotate.isEnabled = false
        bar.rotate.highlightedAction = false
        guard let edit, edit.needsSave, rotationSaves.insert(edit.file).inserted else { return }
        // AppKit can run a nested modal loop while awaiting a termination
        // reply. Do not schedule the write or its reply behind that same
        // main-queue block. A run-loop source can fire in either mode.
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let result = Result { try edit.save() }
            RunLoop.main.perform(inModes: [.common, .modalPanel]) { [self] in
                MainActor.assumeIsolated { didSaveRotation(edit, result) }
            }
        }
    }

    private func didSaveRotation(_ edit: VideoRotation, _ result: Result<Void, Error>) {
        rotationSaves.remove(edit.file)
        switch result {
        case .success:
            ui.playlist.refreshRotatedFile(edit.file)
        case .failure(let error):
            let reason = (error as? LocalizedError)?.errorDescription ?? "请检查磁盘空间和文件权限。"
            let name = library.isPrivateSession ? "当前视频" : "「\(edit.file.lastPathComponent)」"
            if terminationPending || !window.isVisible {
                let alert = NSAlert()
                alert.messageText = "\(name)的旋转未保存"
                alert.informativeText = "\(reason)原文件未被覆盖。"
                alert.addButton(withTitle: "知道了")
                alert.runModal()
            } else {
                ui.show("旋转未保存 · \(reason)", seconds: 5)
            }
        }
        if terminationPending {
            finishTerminationIfReady()
        } else if active == edit.file && !loaded {
            // Rapid A → B → A: wait for the new file to exist before
            // reopening it, instead of decoding the old orientation.
            startLoadingVideo(edit.file)
        }
    }

    func finishTerminationIfReady() {
        guard terminationPending, markerExport == nil, rotationSaves.isEmpty else { return }
        NSApp.reply(toApplicationShouldTerminate: true)
    }
}
