import AppKit

enum MenuKind: String {
    case app, file = "文件", playback = "播放", video = "视频", tracks = "字幕与音轨"
    case preferences = "操作设置", window = "窗口", help = "帮助", recent = "最近播放"
    case speed = "播放速度", loop = "区间循环", context = "菜单", order = "播放顺序"
    case seek = "方向键跳转", volume = "音量步长", subtitle = "字幕轨道", audio = "音频轨道"
    case secondTrack = "第二字幕轨道"
    case timeline = "主进度条预览", style = "字幕设置", font = "字体", fontSize = "字号"
    case fontColor = "字幕颜色", border = "描边", offset = "垂直位置", language = "优先字幕语言"
    case zoom = "画面缩放", ratio = "宽高比", playlistSettings = "播放列表设置"
}

private final class ActionItem: NSMenuItem {
    var invoke: (() -> Void)?
    @objc func call() { invoke?() }
}

private final class PlayerMenu: NSMenu {
    var kind: MenuKind = .context
}

extension PlayerController: NSMenuDelegate {
    func installMenus() {
        let main = NSMenu()
        for kind in [MenuKind.app, .file, .playback, .video, .tracks, .preferences, .window, .help] {
            let item = NSMenuItem()
            item.submenu = menu(kind)
            main.addItem(item)
        }
        NSApp.mainMenu = main
    }
    func refreshMenuBindings() {
        for item in NSApp.mainMenu?.items ?? [] {
            if let submenu = item.submenu as? PlayerMenu { menuNeedsUpdate(submenu) }
        }
    }
    func menu(_ kind: MenuKind) -> NSMenu {
        let result = PlayerMenu(title: kind == .app ? playerName : kind.rawValue)
        result.kind = kind
        result.autoenablesItems = false
        result.delegate = self
        populate(result, kind)
        return result
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let menu = menu as? PlayerMenu else { return }
        menu.removeAllItems()
        populate(menu, menu.kind)
    }
    func popup(_ kind: MenuKind, from button: NSButton) {
        guard let window = button.window, !isShowingPopup else { return }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let center = NSPoint(x: anchor.midX, y: anchor.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? window.screen else { return }
        let visible = screen.visibleFrame
        let menu = menu(kind)
        let size = menu.size
        // Compute the top edge in screen space (y increases upward). Convert
        // back to the flipped button only once, so AppKit keeps the anchor
        // accessible and attached to the player, including in full screen.
        let left = max(visible.minX, min(center.x - size.width / 2, visible.maxX - size.width))
        let x = button.userInterfaceLayoutDirection == .rightToLeft ? left + size.width : left
        let above = anchor.maxY + 6 + size.height
        let below = anchor.minY - 6
        let fitsBelow = below - size.height >= visible.minY
        let top = above > visible.maxY && fitsBelow ? below : min(above, visible.maxY)
        isShowingPopup = true
        defer { isShowingPopup = false; reveal() }
        let point = window.convertPoint(fromScreen: NSPoint(x: x, y: top))
        menu.popUp(positioning: nil, at: button.convert(point, from: nil), in: button)
    }
    private func populate(_ result: NSMenu, _ kind: MenuKind) {
        // The user can still clear the queue after choosing to keep it.
        var canClearPlayback: Bool { !library.items.isEmpty || active != nil || !recentFiles.isEmpty }
        func add(_ title: String, _ key: String = "", _ flags: NSEvent.ModifierFlags = [],
                 icon: String? = nil, check: Bool = false, enabled: Bool = true,
                 _ body: @escaping (PlayerController) -> Void) {
            let item = ActionItem(title: title, action: #selector(ActionItem.call), keyEquivalent: key)
            item.keyEquivalentModifierMask = flags
            item.target = item
            item.invoke = { [weak self] in if let self { body(self) } }
            if let icon { item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
            item.state = check ? .on : .off
            item.isEnabled = enabled
            result.addItem(item)
        }
        func command(_ action: PlayerAction, _ title: String, icon: String? = nil,
                     check: Bool = false, enabled: Bool = true) {
            let editing = NSApp.keyWindow?.firstResponder is NSTextView || NSApp.keyWindow?.windowController is AdvancedPanel
            let shortcut = editing ? nil : bindings.shortcut(for: action)
            add(title, shortcut?.key ?? "", shortcut?.flags ?? [], icon: icon, check: check, enabled: enabled) {
                if let event = NSApp.currentEvent, event.type == .keyDown, event.keyCode == 48,
                   let tabAction = $0.bindings.action(for: event) {
                    $0.perform(tabAction, event: event)
                    return
                }
                $0.perform(action)
            }
        }
        func divider() { result.addItem(.separator()) }
        func sub(_ child: MenuKind, enabled: Bool = true, icon: String? = nil) {
            let item = NSMenuItem(title: child.rawValue, action: nil, keyEquivalent: "")
            item.submenu = menu(child)
            item.isEnabled = enabled
            if let icon { item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
            result.addItem(item)
        }
        func pref(_ title: String, _ key: String, enabled: Bool = true) {
            add(title, check: defaults.bool(forKey:key), enabled: enabled) { player in
                player.defaults.set(!player.defaults.bool(forKey:key), forKey:key)
                if key == "remember" { player.ui.playlist.refresh(player.library) }
                if key == "naturalWheel" { player.preferences.refresh() }
                if key == "remember" || key == "playlist.persist" {
                    player.library.syncPlaylistPreference()
                    player.updateRecent()
                }
            }
        }
        func playlist() {
            command(.playlist, ui.sidebar.isHidden || ui.playlist.showingMarkers ? "显示播放列表" : "隐藏播放列表", icon: "list.bullet")
            command(.markers, ui.sidebar.isHidden || !ui.playlist.showingMarkers ? "显示标记" : "隐藏标记", icon: "bookmark")
        }
        func fullscreen() {
            command(.fullScreen, fullScreen ? "退出全屏" : "进入全屏", icon: "arrow.up.left.and.arrow.down.right")
        }
        func play() {
            command(.playPause, paused ? "播放" : "暂停", icon: paused ? "play.fill" : "pause.fill")
        }
        func feedback() {
            command(.feedback, PlayerAction.feedback.title + "…", icon: "bubble.left.and.bubble.right")
            result.items.last?.toolTip = AboutPanel.feedbackHint
        }
        func autoNextItem() {
            add("播完自动播放下一项", icon: "play.square.stack", check: autoNext) { $0.toggleAutoNext() }
        }
        switch kind {
        case .app:
            add("关于 \(playerName)") { $0.aboutPanel.showWindow(nil) }
            add("快捷键与鼠标…", ",", .command) { $0.preferences.show() }
            add("默认播放器…", ",", [.command, .option]) { $0.showAdvanced("associations") }
            divider()
            add("隐藏 \(playerName)", "h", .command) { _ in NSApp.hide(nil) }
            add("隐藏其他", "h", [.command,.option]) { _ in NSApp.hideOtherApplications(nil) }
            add("全部显示") { _ in NSApp.unhideAllApplications(nil) }
            divider()
            add("退出 \(playerName)", "q", .command) { _ in NSApp.terminate(nil) }
        case .file:
            command(.open, "打开文件或文件夹…", icon: "folder")
            command(.append, "添加到播放列表…")
            command(.duplicateTab, "复制当前标签页", icon: "plus.square.on.square", enabled: loaded)
            if !hideRecent { sub(.recent, enabled: canClearPlayback) }
            divider()
            playlist()
            command(.revealFile, "在访达中显示", enabled: loaded)
            divider()
            add(NSApp.keyWindow === window && !tabs.isEmpty ? "关闭标签页" : "关闭窗口", "w", .command) { player in
                if NSApp.keyWindow === player.window && !player.tabs.isEmpty { player.closeTab(player.selectedTab) }
                else { NSApp.keyWindow?.performClose(nil) }
            }
        case .recent:
            for url in recentFiles {
                add(url.lastPathComponent) { $0.open([url]) }
                result.items.last?.toolTip = url.path
            }
            if !recentFiles.isEmpty { divider() }
            add("清除播放记忆…", enabled: canClearPlayback) { player in
                player.confirmClearHistory()
            }
        case .context:
            command(.open, "打开文件…", icon: "folder")
            if loaded { command(.duplicateTab, "复制当前标签页", icon: "plus.square.on.square") }
            if !hideRecent { sub(.recent, enabled: canClearPlayback, icon: "clock.arrow.circlepath") }
            divider()
            if loaded { play() }
            sub(.playback, enabled: loaded, icon: "play.circle")
            sub(.video, enabled: loaded, icon: "film")
            sub(.tracks, enabled: loaded, icon: "captions.bubble")
            sub(.speed, enabled: loaded, icon: "speedometer")
            divider()
            playlist()
            fullscreen()
            command(.pin, "窗口置顶", icon: "pin", check: window.level == .floating)
            sub(.preferences, icon: "slider.horizontal.3")
            divider()
            feedback()
        case .playback:
            play()
            command(.stop, "停止", enabled: active != nil)
            command(.previous, "上一个", enabled: !library.items.isEmpty)
            command(.next, "下一个", enabled: !library.items.isEmpty)
            sub(.order)
            divider()
            command(.backward, "后退 \(seekStep) 秒", enabled: loaded)
            command(.forward, "前进 \(seekStep) 秒", enabled: loaded)
            command(.undoSeek, "撤销上次跳转", enabled: !jumps.isEmpty)
            command(.frameBack, "上一帧", enabled: loaded)
            command(.frameNext, "下一帧", enabled: loaded)
            sub(.speed, enabled: loaded)
            sub(.loop, enabled: loaded)
            divider()
            command(.volumeUp, "增大音量")
            command(.volumeDown, "减小音量")
            command(.mute, "静音", check: muted)
        case .order:
            autoNextItem()
            let shuffle = defaults.bool(forKey: "playback.shuffle")
            add("随机播放", icon: "shuffle", check: shuffle) { player in
                player.defaults.set(!shuffle, forKey: "playback.shuffle")
                player.applyAdvanced("playback.shuffle")
                player.refreshAdvanced()
            }
            divider()
            add("顺序播放", icon: "list.number", check: repeatMode == .off && !shuffle && autoNext) { player in
                player.defaults.set(false, forKey: "playback.shuffle")
                player.defaults.set(true, forKey: "autoNext")
                player.shuffle = ShuffleQueue()
                player.setRepeatMode(.off, feedback: "顺序播放")
                player.refreshAdvanced()
            }
            for mode in [RepeatMode.list, .one] {
                let active = repeatMode == mode
                add(mode.title, icon: mode.icon, check: active) { $0.setRepeatMode(active ? .off : mode) }
            }
        case .speed:
            command(.slower, "减速 10%")
            command(.normalSpeed, "恢复原速")
            command(.faster, "加速 10%")
            divider()
            for rate in [0.25,0.5,0.75,1,1.25,1.5,1.75,2,2.5,3,4] {
                add("\(rate)×", check: speed == rate) { $0.setSpeed(rate) }
            }
        case .loop:
            command(.loopA, "标记起点 A")
            command(.loopB, "标记终点 B", enabled: loopStart != nil)
            command(.loopClear, "取消区间循环", enabled: loopStart != nil)
        case .video:
            fullscreen()
            sub(.zoom, enabled: loaded)
            sub(.ratio, enabled: loaded)
            command(.rotate, "顺时针旋转 90°", enabled: loaded && !ui.audioOnly)
            divider()
            add("启用片段标记", check: markingEnabled) { $0.setMarkingEnabled(!$0.markingEnabled) }
            command(.markClip, markerStore.timeline.pending == nil ? "标记起点" : "标记结束", icon: "bookmark.fill",
                    enabled: canMarkClip)
            if markerStore.timeline.pending != nil { add("取消标记起点") { $0.cancelMarkerStart() } }
            command(.screenshot, "保存当前帧…", enabled: loaded && !ui.audioOnly)
            command(.copyFrame, "复制当前帧", enabled: canCapture)
            add(captureTimer == nil ? "连续截图…" : "停止连续截图", enabled: canCapture) { $0.toggleBurst() }
            command(.info, "播放信息", check: !ui.info.isHidden, enabled: loaded)
        case .zoom:
            command(.zoomIn, "放大")
            command(.zoomOut, "缩小")
            command(.zoomReset, "适合窗口")
        case .ratio:
            for (label, value) in [("原始比例","-1"),("16∶9","16:9"),("4∶3","4:3"),("2.35∶1","2.35:1"),("1∶1","1:1")] {
                add(label) { $0.engine.setString("video-aspect-override", value: value) }
            }
        case .tracks:
            sub(.audio, enabled: loaded)
            sub(.subtitle, enabled: loaded)
            sub(.secondTrack, enabled: loaded)
            sub(.style, icon: "textformat.size")
            divider()
            command(.openSubtitle, "载入外部字幕…", enabled: loaded)
            command(.subtitles, "显示字幕", check: loaded && engine.getString("sub-visibility") == "yes", enabled: loaded)
            divider()
            command(.subtitleEarlier, "字幕提前 0.1 秒", enabled: loaded)
            command(.subtitleLater, "字幕推迟 0.1 秒", enabled: loaded)
            command(.subtitleReset, "重置字幕时间", enabled: loaded)
        case .subtitle, .audio, .secondTrack:
            let subtitle = kind != .audio
            let second = kind == .secondTrack
            let property = second ? "secondary-sid" : subtitle ? "sid" : "aid"
            let selectID = engine.getString(property)
            let count = loaded ? Int(number("track-list/count")) : 0
            for i in 0..<count {
                let track = "track-list/\(i)/"
                guard engine.getString(track+"type") == (subtitle ? "sub" : "audio"),
                      let id = engine.getString(track+"id") else { continue }
                let parts = ["title", "lang", "codec"].compactMap { engine.getString(track + $0) }.filter { !$0.isEmpty }
                let name = parts.isEmpty ? "轨道 \(id)" : parts.joined(separator:" · ")
                add(name, check: selectID == id) { player in
                    if subtitle {
                        player.selectSubtitleTrack(id, secondary: second)
                        player.refreshAdvanced()
                    } else {
                        player.engine.setString(property, value: id)
                        player.ui.show(name)
                    }
                }
            }
            if second {
                if !result.items.isEmpty { divider() }
                add("关闭第二字幕", check: selectID == nil || selectID == "no") {
                    $0.selectSubtitleTrack("no", secondary: true)
                    $0.refreshAdvanced()
                }
            } else if result.items.isEmpty { add("没有可用轨道", enabled: false) { _ in } }
            else {
                divider()
                let action: PlayerAction = subtitle ? .subtitleNext : .audioNext
                command(action, action.title)
            }
        case .window:
            command(.previousTab, "上一个标签页", enabled: tabs.count > 1)
            command(.nextTab, "下一个标签页", enabled: tabs.count > 1)
            divider()
            add("恢复控制栏默认位置", enabled: ui.controlPosition != nil && miniState == nil) {
                $0.ui.moveControls(to: nil)
                $0.reveal()
            }
            command(.miniPlayer, miniState == nil ? "进入画中画" : "退出画中画", enabled: (canCapture || miniState != nil) && !fullScreen)
            command(.hidePlayer, "暂停并隐藏播放器")
            add("最小化", "m", .command) { _ in NSApp.keyWindow?.miniaturize(nil) }
            add("缩放") { _ in NSApp.keyWindow?.performZoom(nil) }
            command(.pin, "窗口置顶", check: window.level == .floating)
            add("切换全屏", "f", [.control,.command]) { $0.toggleFullScreen() }
        case .playlistSettings:
            add("进阶设置…", icon: "slider.horizontal.3") { $0.showAdvanced() }
            add("默认播放器…", icon: "play.square.stack") { $0.showAdvanced("associations") }
            divider()
            add("调节缩略图大小", check: ui.playlist.showsSizeControls) { $0.ui.playlist.toggleSizeControls() }
        case .preferences:
            command(.preferences, "快捷键与鼠标…", icon: "keyboard")
            add("进阶设置…", icon: "slider.horizontal.3") { $0.showAdvanced() }
            add("默认播放器…", icon: "play.square.stack") { $0.showAdvanced("associations") }
            divider()
            add("单击画面播放或暂停", check: bindings.action(for: .click) == .playPause) { player in
                player.bindings.setMouse(.click, to: player.bindings.action(for: .click) == .playPause ? .none : .playPause)
                player.preferences.refresh()
            }
            add("滚轮改为快进快退", check: bindings.scroll(.wheel) == .seek) { player in
                player.bindings.setScroll(.wheel, to: player.bindings.scroll(.wheel) == .seek ? .volume : .seek)
                player.preferences.refresh()
            }
            pref("鼠标滚轮跟随系统滚动方向", "naturalWheel")
            sub(.seek)
            sub(.volume)
            sub(.timeline)
            sub(.style)
            divider()
            pref("自动载入同目录媒体", "siblings")
            pref("仅载入相似剧集", "similarOnly", enabled: defaults.bool(forKey: "siblings"))
            result.items.last?.toolTip = "根据文件名中的剧名和集数匹配。没有集数的素材可在播放列表右键选择「添加当前目录的所有视频」。"
            autoNextItem()
            pref("记录最近播放和进度", "remember")
            pref("再次打开时续播", "resume", enabled: defaults.bool(forKey: "remember"))
            pref("自动保存并恢复播放列表", "playlist.persist", enabled: defaults.bool(forKey: "remember"))
        case .timeline:
            for (label, width) in [("仅显示时间", 0), ("小", 150), ("中", 200), ("大", 280), ("特大", 360)] {
                add(label, check: defaults.integer(forKey: "preview.width") == width) {
                    $0.defaults.set(width, forKey: "preview.width")
                    $0.bar.seek.resetHover()
                }
            }
        case .style:
            sub(.font)
            sub(.fontSize)
            sub(.fontColor)
            sub(.border)
            sub(.offset)
            sub(.language)
            divider()
            add("覆盖 ASS 字幕样式", check: defaults.bool(forKey: "subtitle.override")) {
                $0.setSubtitleOption("subtitle.override", !$0.defaults.bool(forKey: "subtitle.override"))
            }
            add("恢复默认字幕设置") { player in
                for key in SubtitleOptions.defaults.keys { player.defaults.removeObject(forKey: key) }
                player.applySubtitleSettings(changed: nil)
                player.refreshAdvanced()
            }
        case .font, .fontColor, .language:
            let key: String
            let choices: [(String, String)]
            if kind == .font {
                key = "subtitle.font"
                choices = [("默认字体", "sans-serif"), ("苹方", "PingFang SC"), ("宋体", "Songti SC"),
                           ("楷体", "Kaiti SC"), ("黑体", "Heiti SC"), ("Helvetica Neue", "Helvetica Neue"),
                           ("Arial", "Arial"), ("Menlo", "Menlo")]
            } else if kind == .fontColor {
                key = "subtitle.color"
                choices = [("白色", "#FFFFFF"), ("浅黄", "#FFF3A1"), ("金黄", "#FFD60A"),
                           ("天蓝", "#64D2FF"), ("薄荷绿", "#63E6B0"), ("橙色", "#FF9F0A")]
            } else {
                key = "subtitle.language"
                choices = SubtitleOptions.languages
            }
            for (name, value) in choices {
                add(name, check: defaults.string(forKey: key) == value) { $0.setSubtitleOption(key, value) }
            }
        case .fontSize, .border, .offset:
            let key = kind == .fontSize ? "subtitle.size" : kind == .border ? "subtitle.border" : "subtitle.offset"
            let current = defaults.integer(forKey: key)
            let values = kind == .fontSize ? [25,35,45,55,65,75,90,105] : kind == .border ? [0,1,2,3,4,5,6] : [0,5,10,15,20,30,45,65,80]
            if kind != .border {
                for action in (kind == .fontSize ? [PlayerAction.subtitleLarger, .subtitleSmaller] : [.subtitleUp, .subtitleDown]) {
                    command(action, action.title)
                }
                divider()
            }
            for n in Set(values + [current]).sorted() {
                let label = kind == .offset ? (n == 0 ? "底部" : "上移 \(n)%") : (n == 0 ? "无描边" : String(n))
                add(label, check: n == current) { $0.setSubtitleOption(key, n) }
            }
        case .seek, .volume:
            let seek = kind == .seek
            let name = seek ? "seekStep" : "volumeStep"
            for n in seek ? [1,3,5,10,15,30,60] : [1,2,5,10] {
                add("\(n)" + (seek ? " 秒" : "%"), check: defaults.integer(forKey: name) == n) { $0.defaults.set(n, forKey: name) }
            }
        case .help:
            add("鼠标与快捷键", "/", .command) { $0.help() }
            divider()
            feedback()
            add("联系作者…", icon: "envelope") { $0.aboutPanel.showWindow(nil) }
        }
    }
    func pin() {
        window.level = window.level == .floating ? .normal : .floating
        ui.show(window.level == .floating ? "窗口已置顶" : "已取消置顶")
    }
    func help() {
        let alert = NSAlert()
        alert.messageText = "\(playerName) 操作指南"
        alert.informativeText = """
        \(hint("播放 / 暂停", .playPause))　\(hint("切换全屏", .fullScreen))
        \(hint("后退", .backward))　\(hint("前进", .forward))　每次 \(seekStep) 秒
        \(hint("上一帧", .frameBack))　\(hint("下一帧", .frameNext))
        \(hint("播放列表", .playlist))　\(hint("撤销跳转", .undoSeek))
        \(hint("标记起点和结束", .markClip))　\(hint("查看标记", .markers))
        \(hint("字幕", .subtitles))　\(hint("保存当前帧", .screenshot))

        默认双击画面播放或暂停，双击顶部切换全屏。
        上一项左侧的图标开关自动连播，下一项右侧的箭头切换列表循环、单个循环和关闭循环。
        拖动控制栏空白处或两端时间可移动整栏，双击可恢复底部居中。
        点击顶部「＋」复制当前视频，各标签独立记住进度，共用播放列表。
        \(hint("复制标签页", .duplicateTab))　\(hint("下一个标签页", .nextTab))　关闭标签页 ⌘W

        主进度条的预览始终贴在上方，优先显示在字幕前。按住 ⇧ 精细定位。
        \(hint("在 GitHub 提交反馈", .feedback))　也可以在「联系作者」中通过邮件反馈。
        播放列表中单击选中，双击播放。单击缩略图底部进度条跳转，拖动只预览。
        拖入上半区直接播放，下半区仅添加。列表底部齿轮可打开进阶设置。
        按 ⌘, 查看或修改所有快捷键和鼠标操作。
        """
        alert.addButton(withTitle:"知道了")
        alert.beginSheetModal(for: window)
    }
}
