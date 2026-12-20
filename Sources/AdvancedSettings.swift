import AppKit

extension PlayerController {
    func showAdvanced(_ page: String? = nil) {
        if advanced == nil {
            advanced = AdvancedPanel(defaults: defaults, sections: { [weak self] in self?.advancedSections() ?? [] },
                                     onChange: { [weak self] in self?.applyAdvanced($0) })
        }
        advanced?.show(page: page)
    }
    func refreshAdvanced() { advanced?.refresh() }

    func advancedSections() -> [AdvancedSection] {
        let dual = defaults.bool(forKey: "subtitle.dual")
        let languages = SubtitleOptions.languages.map { ($0.1, $0.0) }
        let hasList = !library.items.isEmpty
        let timerText = stopTimer.map { "将在 " + DateFormatter.localizedString(from: $0.fireDate, dateStyle: .none, timeStyle: .short) + " 停止播放" } ?? "定时停止"
        let eq = AdvancedMedia.frequencies.enumerated().map { i, hz in
            AdvancedItem("audio.eq.\(i)", hz < 1000 ? "\(hz) Hz" : "\(hz / 1000) kHz", .slider(0, -12...12, 0.5, "dB"))
        }
        return [
            AdvancedSection("playback", "播放", "play.circle", [
                AdvancedGroup("片头与片尾", [
                    .init("playback.intro", "跳过片头", .integer(0, 0...300, 1, "秒")),
                    .init("playback.outro", "跳过片尾", .integer(0, 0...300, 1, "秒"),
                          "设为 0 可关闭。优先续播，时长不足的短片不会跳过。")
                ]),
                AdvancedGroup("播放顺序", [
                    .init("playback.shuffle", "随机播放", .toggle(false), "每轮不重复，上一项可返回刚看过的文件。")
                ]),
                AdvancedGroup("睡眠定时器", [
                    .init("playback.minutes", "倒计时", .integer(30, 1...180, 1, "分钟"), enabled: stopTimer == nil),
                    .init("playback.timer", timerText, .button(stopTimer == nil ? "开始计时" : "取消计时"))
                ])
            ]),
            AdvancedSection("video", "画面", "rectangle.on.rectangle", [
                AdvancedGroup("画面调整", [
                    .init("video.brightness", "亮度", .integer(0, -100...100, 1, "")),
                    .init("video.contrast", "对比度", .integer(0, -100...100, 1, "")),
                    .init("video.saturation", "饱和度", .integer(0, -100...100, 1, "")),
                    .init("video.sharpen", "锐化", .slider(0, -1...2, 0.05, ""))
                ]),
                AdvancedGroup("取景", [
                    .init("video.crop", "居中裁剪", .choice("none", [("none","不裁剪"), ("16:9","16∶9"),
                          ("4:3","4∶3"), ("2.35:1","2.35∶1"), ("1:1","1∶1"), ("9:16","9∶16")])),
                    .init("video.mirror", "水平镜像", .toggle(false))
                ])
            ]),
            AdvancedSection("audio", "声音", "waveform", [
                AdvancedGroup("声音调整", [
                    .init("audio.voice", "人声增强", .toggle(false)),
                    .init("audio.normalize", "音量均衡", .toggle(false), "减小片段之间的音量差异。"),
                    .init("audio.delay", "音画同步", .slider(0, -5...5, 0.05, "秒"), "负值提前声音，正值推迟声音。")
                ]),
                AdvancedGroup("五段均衡器", eq)
            ]),
            AdvancedSection("subtitles", "字幕", "captions.bubble", [
                AdvancedGroup("匹配与语言", [
                    .init("subtitle.autoMatch", "自动匹配外挂字幕", .toggle(true), "下次打开视频时，在同目录查找匹配的字幕。"),
                    .init("subtitle.language", "主字幕优先语言", .choice("auto", languages)),
                    .init("subtitle.rememberLanguage", "记住手动选择的语言", .toggle(false))
                ]),
                AdvancedGroup("双字幕", [
                    .init("subtitle.dual", "同时显示两条字幕", .toggle(false), "需要两条可用轨道。可在「字幕与音轨」中指定第二条。"),
                    .init("subtitle.secondLanguage", "第二字幕优先语言", .choice("en", languages), enabled: dual),
                    .init("subtitle.secondPosition", "第二字幕垂直位置", .integer(0, 0...100, 1, "%"), "0 为顶部，100 为底部。", enabled: dual)
                ])
            ]),
            AdvancedSection("window", "窗口", "macwindow", [
                AdvancedGroup("画面比例", [
                    .init("window.fitVideo", "打开视频时适应画面比例", .toggle(true),
                          "切换视频、旋转或裁剪时，窗口随画面自动调整。"),
                    .init("window.lockAspect", "缩放时锁定画面比例", .toggle(true),
                          "拖动窗口边缘或角落时保持视频比例，播放列表宽度单独计算。")
                ]),
                AdvancedGroup("窗口显示", [
                    .init("window.mini", "画中画", .button(miniState == nil ? "进入画中画" : "返回普通窗口"),
                          "在桌面上方显示可拖动的小窗，按 Esc 返回。", enabled: (canCapture || miniState != nil) && !fullScreen),
                    .init("window.borderless", "无边框模式", .toggle(false), "隐藏窗口边框和红黄绿按钮。", enabled: miniState == nil && !fullScreen),
                    .init("window.pauseOnMinimize", "最小化时暂停播放", .toggle(false))
                ])
            ]),
            AdvancedSection("playlist", "播放列表", "list.bullet", [
                AdvancedGroup("查找与排序", [
                    .init("playlist.search", "搜索列表", .button("搜索…"), "按文件名筛选，Esc 退出搜索。", enabled: hasList),
                    .init("playlist.sortBy", "排序方式", .intChoice(0, [(0,"文件名升序"), (1,"文件名降序"), (2,"文件夹"), (3,"格式")])),
                    .init("playlist.sort", "排列当前列表", .button("应用排序"), "也可在列表中拖动文件名调整顺序。", enabled: library.items.count > 1),
                    .init("playlist.showPlayed", "标记已播放的文件", .toggle(true), "播完后标记，也可在列表中右键修改。")
                ]),
                AdvancedGroup("我的列表", [
                    .init("playlist.save", "保存当前列表", .button("另存为…"), enabled: hasList),
                    .init("playlist.manage", "管理已保存的列表", .button("管理…"))
                ])
            ]),
            AdvancedSection("capture", "截图", "camera", [
                AdvancedGroup("当前画面", [
                    .init("capture.subtitles", "截图包含字幕", .toggle(true), "适用于保存、复制和连续截图。"),
                    .init("capture.save", "保存当前帧", .button("保存为 PNG…"), enabled: canCapture),
                    .init("capture.copy", "复制到剪贴板", .button("复制"), enabled: canCapture)
                ]),
                AdvancedGroup("连续截图", [
                    .init("capture.count", "截图数量", .integer(5, 2...60, 1, "张"), enabled: captureTimer == nil),
                    .init("capture.interval", "播放时间间隔", .slider(1, 0.25...10, 0.25, "秒"), enabled: captureTimer == nil),
                    .init("capture.burst", "连续保存画面", .button(captureTimer == nil ? "选择文件夹…" : "停止截图"),
                          "暂停时等待继续播放，切换文件后结束。", enabled: canCapture)
                ])
            ]),
            AdvancedSection("privacy", "隐私", "hand.raised", [
                AdvancedGroup("播放记录", [
                    .init("privacy.session", "无痕播放", .button(library.isPrivateSession ? "结束无痕" : "进入无痕"),
                          library.isPrivateSession ? "已开启。本次不记录最近播放、列表与进度。"
                            : library.containsPrivateItems ? "已结束。当前列表仍不记录，打开新文件后恢复。" : "仅本次生效。已有的播放记录会保留。"),
                    .init("privacy.hideRecent", "隐藏最近播放", .toggle(false), "隐藏欢迎页和菜单中的最近播放入口。"),
                    .init("privacy.clear", "清除播放记忆", .button("清除…"), "可保留当前播放，也可同时停止播放并清空当前列表。")
                ]),
                AdvancedGroup("快速隐藏", [
                    .init("privacy.hide", hint("暂停并隐藏播放器", .hidePlayer), .button("现在隐藏"))
                ])
            ]),
            AdvancedSection("performance", "性能", "speedometer", [
                AdvancedGroup("视频解码", [
                    .init("performance.hwdec", "硬件解码", .choice("auto-safe", [("auto-safe","自动"), ("videotoolbox-copy","VideoToolbox 拷贝"), ("no","关闭")]),
                          "自动模式优先使用兼容的硬解。开启水平镜像时可能需要额外拷贝。"),
                    .init("performance.cacheMB", "播放缓存", .intChoice(0, [(0,"自动"), (32,"32 MB"), (64,"64 MB"), (128,"128 MB"),
                          (256,"256 MB"), (512,"512 MB"), (1024,"1 GB")]),
                          "自动按文件码率分配预读和回看空间。内存紧张时暂时缩减缓存。")
                ]),
                AdvancedGroup("色彩管理", [
                    .init("performance.hdrMapping", "HDR 转 SDR", .choice("bt.2390", [
                        ("bt.2390", "BT.2390"), ("hable", "Hable"), ("mobius", "Mobius"), ("auto", "引擎默认")
                    ]), "仅对 PQ 或 HLG 片源进行色调映射。普通 SDR 片源保持原有设置。")
                ]),
                AdvancedGroup("当前媒体", [
                    .init("performance.status", "解码信息", .info(mediaDecodeInfo())),
                    .init("performance.details", "画面内播放信息", .button(ui.info.isHidden ? "显示" : "隐藏"), enabled: loaded)
                ])
            ]),
            AdvancedSection("associations", "默认播放器", "play.square.stack", [])
        ]
    }

    func applyAdvanced(_ key: String) {
        func focusPlayer(list: Bool = false) {
            advanced?.close()
            if miniState != nil { toggleMiniPlayer() }
            window.makeKeyAndOrderFront(nil)
            if list && ui.sidebar.isHidden { togglePlaylist() }
        }
        switch key {
        case "playback.timer": toggleStopTimer()
        case "playback.shuffle", "reset.playback":
            shuffle = ShuffleQueue()
            if key == "reset.playback" || (defaults.bool(forKey: "playback.shuffle") && repeatMode == .one) {
                defaults.removeObject(forKey: "playback.repeat")
            }
            updatePlaybackOrder()
            if key == "reset.playback", stopTimer != nil { toggleStopTimer() }
        case "window.mini": advanced?.close(); toggleMiniPlayer()
        case "window.borderless": applyWindowStyle()
        case "window.fitVideo", "window.lockAspect": applyVideoSizing(fit: defaults.bool(forKey: key))
        case "reset.window":
            applyWindowStyle()
            applyVideoSizing(fit: true)
        case "playlist.search": focusPlayer(list: true); ui.playlist.focusSearch()
        case "playlist.sort": ui.playlist.sortPlaylist(defaults.integer(forKey: "playlist.sortBy"))
        case "playlist.manage": focusPlayer(list: true); ui.playlist.managePlaylists()
        case "playlist.save": focusPlayer(list: true); ui.playlist.promptSavePlaylist()
        case "playlist.showPlayed", "reset.playlist": ui.playlist.refresh(library)
        case "capture.save": focusPlayer(); screenshot()
        case "capture.copy": focusPlayer(); copyFrame()
        case "capture.burst": focusPlayer(); toggleBurst()
        case "privacy.hideRecent", "reset.privacy": updateRecent()
        case "privacy.session": togglePrivateSession()
        case "privacy.hide": hidePlayer()
        case "privacy.clear": focusPlayer(); confirmClearHistory()
        case "performance.details": toggleInfo()
        case "reset.video", "reset.audio", "reset.subtitles", "reset.performance":
            applyMediaSettings(changed: key)
        default:
            if ["video.", "audio.", "subtitle.", "performance."].contains(where: key.hasPrefix) {
                applyMediaSettings(changed: key)
            }
        }
    }
}
