import AppKit

extension PlayerController {
    var canCapture: Bool { loaded && !ui.audioOnly && active != nil }

    private func saveFrame(_ url: URL, subtitles: Bool) -> Bool {
        canCapture && engine.command(["screenshot-to-file", url.path, subtitles ? "subtitles" : "video"])
    }

    func screenshot() {
        guard canCapture else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = (active?.deletingPathExtension().lastPathComponent ?? playerName)
            + "-" + clockText(time).replacingOccurrences(of: ":", with: "-") + ".png"
        let option = NSButton(checkboxWithTitle: "包含字幕", target: nil, action: nil)
        option.state = defaults.bool(forKey: "capture.subtitles") ? .on : .off
        option.sizeToFit()
        panel.accessoryView = option
        let original = active
        let resume = !paused
        if resume { pause(true) }
        panel.beginSheetModal(for: window) { [weak self] result in
            guard let self, self.active == original else { return }
            if result == .OK, let url = panel.url {
                self.ui.show(self.saveFrame(url, subtitles: option.state == .on) ? "已保存截图" : "截图失败")
            }
            if resume { self.pause(false) }
        }
    }

    func copyFrame() {
        guard canCapture else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(playerName)-\(UUID()).png")
        defer { try? FileManager.default.removeItem(at: file) }
        guard saveFrame(file, subtitles: defaults.bool(forKey: "capture.subtitles")),
              let data = try? Data(contentsOf: file), let image = NSImage(data: data) else {
            ui.show("无法生成截图"); return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        ui.show(pasteboard.writeObjects([image]) ? "截图已复制" : "复制截图失败")
    }

    func cancelBurst() {
        captureTimer?.invalidate()
        captureTimer = nil
    }

    func toggleBurst() {
        if captureTimer != nil { cancelBurst(); ui.show("连续截图已停止"); return }
        guard canCapture else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "保存到此文件夹"
        panel.message = "会创建独立的截图文件夹，按播放时间间隔保存 PNG。暂停时等待继续播放。"
        let original = active
        panel.beginSheetModal(for: window) { [weak self] result in
            guard let self, result == .OK, self.active == original, self.canCapture,
                  let url = panel.url else { return }
            let name = playerName + " " + ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
                + " " + UUID().uuidString.prefix(5)
            let directory = url.appendingPathComponent(String(name), isDirectory: true)
            do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false) }
            catch { self.ui.show("无法创建截图文件夹"); return }
            self.startBurst(in: directory)
        }
    }

    func startBurst(in directory: URL) {
        cancelBurst()
        let total = min(60, max(2, defaults.integer(forKey: "capture.count")))
        let spacing = max(0.25, defaults.double(forKey: "capture.interval"))
        let subtitles = defaults.bool(forKey: "capture.subtitles")
        var previous: Double?
        var count = 0
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] timer in
            guard let self, self.canCapture else { timer.invalidate(); return }
            let position = self.number("time-pos", fallback: self.time)
            if let previous, self.paused || abs(position - previous) + 0.005 < spacing { return }
            let url = directory.appendingPathComponent(String(format: "%03d-%0.3f.png", count+1, position))
            guard self.saveFrame(url, subtitles: subtitles) else {
                self.cancelBurst()
                self.ui.show("连续截图失败")
                self.refreshAdvanced()
                return
            }
            count += 1
            previous = position
            if count >= total {
                self.cancelBurst()
                self.ui.show("已保存 \(count) 张截图")
                self.refreshAdvanced()
            } else {
                self.ui.show(self.paused ? "已保存首张，继续播放后自动连拍" : "连续截图  \(count) / \(total)", seconds: 0.7)
            }
        }
        captureTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        timer.fire()
    }
}
