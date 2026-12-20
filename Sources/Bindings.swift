import AppKit

enum PlayerAction: String, CaseIterable {
    case none, playPause, stop, previous, next, backward, forward
    case backward1, forward1, backward10, forward10, backward30, forward30
    case start, end, frameBack, frameNext, undoSeek
    case slower, normalSpeed, faster
    case volumeUp, volumeDown, mute, subtitles, subtitleEarlier, subtitleLater, subtitleReset
    case subtitleLarger, subtitleSmaller, subtitleUp, subtitleDown, subtitleNext, audioNext
    case loopA, loopB, loopClear, zoomIn, zoomOut, zoomReset, rotate, screenshot
    case hidePlayer, copyFrame, miniPlayer, markClip, markers
    case duplicateTab, previousTab, nextTab
    case fullScreen, playlist, info, pin, open, append, openSubtitle, revealFile, menu, preferences, feedback

    static let groups: [(String, [PlayerAction])] = [
        ("播放", [.playPause, .stop, .previous, .next, .fullScreen, .playlist, .info]),
        ("定位", [.backward, .forward, .backward1, .forward1, .backward10, .forward10,
                .backward30, .forward30, .start, .end, .frameBack, .frameNext, .undoSeek]),
        ("速度与循环", [.slower, .normalSpeed, .faster, .loopA, .loopB, .loopClear]),
        ("声音", [.volumeUp, .volumeDown, .mute, .audioNext]),
        ("字幕", [.subtitles, .openSubtitle, .subtitleNext, .subtitleEarlier, .subtitleLater,
                .subtitleReset, .subtitleLarger, .subtitleSmaller, .subtitleUp, .subtitleDown]),
        ("画面与片段", [.zoomIn, .zoomOut, .zoomReset, .rotate, .screenshot, .copyFrame, .markClip, .markers]),
        ("标签页", [.duplicateTab, .previousTab, .nextTab]),
        ("文件与窗口", [.open, .append, .revealFile, .pin, .miniPlayer, .hidePlayer, .menu, .preferences, .feedback])
    ]

    var title: String {
        switch self {
        case .none: return "无操作"
        case .playPause: return "播放或暂停"
        case .stop: return "停止播放"
        case .previous: return "上一个文件"
        case .next: return "下一个文件"
        case .backward: return "后退一个步长"
        case .forward: return "前进一个步长"
        case .backward1: return "后退 1 秒"
        case .forward1: return "前进 1 秒"
        case .backward10: return "后退 10 秒"
        case .forward10: return "前进 10 秒"
        case .backward30: return "后退 30 秒"
        case .forward30: return "前进 30 秒"
        case .start: return "跳到开头"
        case .end: return "跳到结尾"
        case .frameBack: return "上一帧"
        case .frameNext: return "下一帧"
        case .undoSeek: return "撤销上次跳转"
        case .slower: return "降低速度"
        case .normalSpeed: return "恢复原速"
        case .faster: return "提高速度"
        case .volumeUp: return "增大音量"
        case .volumeDown: return "减小音量"
        case .mute: return "静音或恢复声音"
        case .subtitles: return "显示或隐藏字幕"
        case .subtitleEarlier: return "字幕提前"
        case .subtitleLater: return "字幕延后"
        case .subtitleReset: return "重置字幕时间"
        case .subtitleLarger: return "增大字幕字号"
        case .subtitleSmaller: return "减小字幕字号"
        case .subtitleUp: return "上移字幕"
        case .subtitleDown: return "下移字幕"
        case .subtitleNext: return "切换字幕轨道"
        case .audioNext: return "切换音频轨道"
        case .loopA: return "标记循环起点 A"
        case .loopB: return "标记循环终点 B"
        case .loopClear: return "取消区间循环"
        case .zoomIn: return "放大画面"
        case .zoomOut: return "缩小画面"
        case .zoomReset: return "适合窗口"
        case .rotate: return "顺时针旋转"
        case .screenshot: return "保存当前帧"
        case .hidePlayer: return "暂停并隐藏播放器"
        case .markClip: return "标记片段起点或终点"
        case .markers: return "显示或隐藏标记"
        case .copyFrame: return "复制当前帧"
        case .miniPlayer: return "切换画中画"
        case .duplicateTab: return "复制当前标签页"
        case .previousTab: return "上一个标签页"
        case .nextTab: return "下一个标签页"
        case .fullScreen: return "切换全屏"
        case .playlist: return "显示或隐藏播放列表"
        case .info: return "播放信息"
        case .pin: return "窗口置顶"
        case .open: return "打开文件或文件夹"
        case .append: return "添加到播放列表"
        case .openSubtitle: return "载入外部字幕"
        case .revealFile: return "在访达中显示"
        case .menu: return "打开功能菜单"
        case .preferences: return "快捷键与鼠标"
        case .feedback: return "在 GitHub 提交反馈"
        }
    }

    var allowsRepeat: Bool {
        switch self {
        case .backward, .forward, .backward1, .forward1, .backward10, .forward10, .backward30, .forward30,
             .frameBack, .frameNext, .volumeUp, .volumeDown, .slower, .faster, .zoomIn, .zoomOut,
             .subtitleEarlier, .subtitleLater, .subtitleLarger, .subtitleSmaller, .subtitleUp, .subtitleDown:
            return true
        default: return false
        }
    }
}

enum MouseInput: String, CaseIterable {
    case click, doubleClick, rightClick, middleClick, backButton, forwardButton
    var title: String {
        switch self {
        case .click: return "左键单击"
        case .doubleClick: return "左键双击"
        case .rightClick: return "右键单击"
        case .middleClick: return "中键单击"
        case .backButton: return "后退侧键"
        case .forwardButton: return "前进侧键"
        }
    }
    var key: String { "mouse." + rawValue }
    var initial: PlayerAction {
        switch self {
        case .click: return .none
        case .doubleClick: return .playPause
        case .rightClick: return .menu
        case .middleClick: return .mute
        case .backButton: return .previous
        case .forwardButton: return .next
        }
    }
}

enum ScrollInput: String, CaseIterable {
    case wheel, horizontalWheel, trackpad, horizontalTrackpad, pinch
    var title: String {
        switch self {
        case .wheel: return "纵向滚轮"
        case .horizontalWheel: return "横向滚轮"
        case .trackpad: return "双指上下滑动"
        case .horizontalTrackpad: return "双指左右滑动"
        case .pinch: return "双指捏合"
        }
    }
    var key: String { "scroll." + rawValue }
}

enum ScrollAction: String, CaseIterable {
    case none, volume, seek, speed, zoom, playlist
    var title: String {
        switch self {
        case .none: return "无操作"
        case .volume: return "调节音量"
        case .seek: return "快进或后退"
        case .speed: return "调节播放速度"
        case .zoom: return "缩放画面"
        case .playlist: return "上一个或下一个文件"
        }
    }
}

/// A menu-equivalent character plus the four assignable modifiers. Device flags,
/// Caps Lock, function-key and numeric-pad bits never distinguish two bindings.
struct KeyChord: Hashable, Codable {
    let key: String
    private let bits: UInt
    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: bits) }

    init(_ key: String, _ flags: NSEvent.ModifierFlags = []) {
        self.key = key.lowercased()
        bits = flags.intersection([.control, .option, .shift, .command]).rawValue
    }

    init?(_ event: NSEvent) {
        guard event.type == .keyDown || event.type == .keyUp else { return nil }
        // Reinterpreting a function key with an empty modifier mask can
        // collapse F1–F35 into the same legacy U+0010 control character.
        if let raw = event.charactersIgnoringModifiers, raw.unicodeScalars.count == 1,
           let scalar = raw.unicodeScalars.first, (0xF704...0xF726).contains(scalar.value) {
            self.init(raw, event.modifierFlags)
            return
        }
        let key: String
        switch event.keyCode {
        case 36, 76: key = "\r"
        case 48: key = "\t"
        case 49: key = " "
        case 53: key = "\u{1B}"
        case 96: key = "\u{F708}"
        case 97: key = "\u{F709}"
        case 115: key = "\u{F729}"
        case 116: key = "\u{F72C}"
        case 119: key = "\u{F72B}"
        case 121: key = "\u{F72D}"
        case 123: key = "\u{F702}"
        case 124: key = "\u{F703}"
        case 125: key = "\u{F701}"
        case 126: key = "\u{F700}"
        default:
            guard let input = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers,
                  input.count == 1, input != "\u{10}" else { return nil }
            key = input
        }
        self.init(key, event.modifierFlags)
    }

    var reserved: Bool {
        if key == "\u{1B}" || key == "\u{7F}" || key == "\u{F728}" { return true }
        guard flags.contains(.command) else { return false }
        return ["q", "h", "m", "w", ",", "/", "\t", " ", "`"].contains(key)
            || (key == "f" && flags.contains(.control))
    }

    var label: String {
        if key == "\u{10}" { return "请重新录入" }
        let modifiers = (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "")
        let special = [" ": "空格", "\t": "Tab", "\r": "回车", "\u{F700}": "↑", "\u{F701}": "↓",
                       "\u{F702}": "←", "\u{F703}": "→", "\u{F729}": "Home", "\u{F72B}": "End",
                       "\u{F72C}": "Page Up", "\u{F72D}": "Page Down"]
        if let value = key.unicodeScalars.first?.value, (0xF704...0xF726).contains(value) {
            return modifiers + "F\(value - 0xF703)"
        }
        return modifiers + (special[key] ?? key.uppercased())
    }
}

final class InputBindings {
    enum Assignment: Equatable {
        case assigned, reserved, conflict(PlayerAction)
    }

    private static let initial: [PlayerAction: [KeyChord]] = [
        .hidePlayer: [.init("\u{F70B}")], .copyFrame: [.init("c", [.command, .shift])],
        .miniPlayer: [.init("p", [.option, .command])],
        .markClip: [.init("b")], .markers: [.init("b", .shift)],
        .feedback: [.init("i", [.option, .command])],
        .playPause: [.init(" ")], .stop: [.init("s", .command)],
        .previous: [.init("\u{F72C}")], .next: [.init("\u{F72D}")],
        .backward: [.init("\u{F702}")], .forward: [.init("\u{F703}")],
        .backward1: [.init("\u{F702}", .shift)], .forward1: [.init("\u{F703}", .shift)],
        .backward10: [.init("\u{F702}", .option)], .forward10: [.init("\u{F703}", .option)],
        .backward30: [.init("\u{F702}", .control)], .forward30: [.init("\u{F703}", .control)],
        .start: [.init("\u{F729}")], .end: [.init("\u{F72B}")],
        .frameBack: [.init("d")], .frameNext: [.init("f")], .undoSeek: [.init("z", .command)],
        .slower: [.init("x")], .normalSpeed: [.init("z")], .faster: [.init("c")],
        .volumeUp: [.init("\u{F700}")], .volumeDown: [.init("\u{F701}")],
        .mute: [.init("m")], .subtitles: [.init("h"), .init("h", .option)],
        .subtitleEarlier: [.init(",")], .subtitleLater: [.init(".")],
        .loopA: [.init("[")], .loopB: [.init("]")], .loopClear: [.init("/")],
        .zoomIn: [.init("=")], .zoomOut: [.init("-")], .zoomReset: [.init("0")],
        .rotate: [.init("k", .option)], .screenshot: [.init("e", .control)],
        .fullScreen: [.init("\r")], .playlist: [.init("\u{F709}")], .info: [.init("\t")],
        .duplicateTab: [.init("t", .command)], .previousTab: [.init("\t", [.control, .shift])],
        .nextTab: [.init("\t", .control)],
        .pin: [.init("t", [.option, .command])], .open: [.init("o", .command)],
        .append: [.init("o", [.command, .shift])], .openSubtitle: [.init("l", .command)],
        .revealFile: [.init("r", .command)], .preferences: [.init("\u{F708}")]
    ]

    private let defaults: UserDefaults
    private let storageKey = "keyboardBindings"
    private var keys = initial
    private var actions: [KeyChord: PlayerAction] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([String: [KeyChord]].self, from: data) {
            // A user-assigned shortcut from an earlier version always wins
            // over a newly introduced default shortcut.
            let occupied = Set(saved.values.flatMap { $0 })
            for action in PlayerAction.allCases where saved[action.rawValue] == nil {
                keys[action]?.removeAll { occupied.contains($0) }
            }
            for (name, values) in saved {
                guard let action = PlayerAction(rawValue: name) else { continue }
                keys[action] = Array(values.prefix(2))
            }
        }
        indexShortcuts()
    }

    private func indexShortcuts() {
        actions.removeAll(keepingCapacity: true)
        for action in PlayerAction.allCases where action != .none {
            for chord in keys[action] ?? [] { actions[chord] = action }
        }
    }

    func action(for event: NSEvent) -> PlayerAction? {
        guard let chord = KeyChord(event) else { return nil }
        return action(for: chord)
    }
    func action(for chord: KeyChord) -> PlayerAction? { actions[chord] }
    func chords(for action: PlayerAction) -> [KeyChord] { keys[action] ?? [] }
    // A legacy F-key assignment no longer contains the physical key number.
    // Keep the editable slot, but don't advertise a broken menu shortcut.
    private func primary(for action: PlayerAction) -> KeyChord? {
        keys[action]?.first { $0.key != "\u{10}" }
    }
    func shortcut(for action: PlayerAction) -> (key: String, flags: NSEvent.ModifierFlags)? {
        guard let chord = primary(for: action) else { return nil }
        // Shift-Tab has its own AppKit menu character. A literal tab with
        // Shift can also match unshifted Ctrl-Tab and reverse navigation.
        let backtab = chord.key == "\t" && chord.flags.contains(.shift)
        return (backtab ? "\u{19}" : chord.key, chord.flags)
    }
    func label(for action: PlayerAction) -> String { primary(for: action)?.label ?? "" }

    @discardableResult
    func assign(_ chord: KeyChord?, to action: PlayerAction, slot: Int = 0, replace: Bool = false) -> Assignment {
        guard action != .none, (0...1).contains(slot), chord?.reserved != true else { return .reserved }
        var selected = keys[action] ?? []
        if let chord, let owner = actions[chord] {
            if owner == action { return .assigned }
            guard replace else { return .conflict(owner) }
            keys[owner]?.removeAll { $0 == chord }
        }
        if selected.indices.contains(slot) { selected.remove(at: slot) }
        if let chord { selected.insert(chord, at: min(slot, selected.count)) }
        keys[action] = selected
        indexShortcuts()
        var changes: [String: [KeyChord]] = [:]
        for (action, values) in keys where values != Self.initial[action] { changes[action.rawValue] = values }
        if let data = try? JSONEncoder().encode(changes) { defaults.set(data, forKey: storageKey) }
        return .assigned
    }

    func resetKeyboard() {
        defaults.removeObject(forKey: storageKey)
        keys = Self.initial
        indexShortcuts()
    }

    func action(for input: MouseInput, onWelcomeScreen: Bool = false) -> PlayerAction {
        // Old versions stored only clickPause. An explicit mouse binding wins.
        let legacyPlay = input == .click && defaults.bool(forKey: "clickPause")
        let action = defaults.string(forKey: input.key).flatMap(PlayerAction.init(rawValue:))
            ?? (legacyPlay ? .playPause : input.initial)
        if onWelcomeScreen {
            if input == .doubleClick && (action == .playPause || action == .fullScreen) { return .open }
            if input == .click && action == .playPause { return .none }
        }
        return action
    }

    func setMouse(_ input: MouseInput, to action: PlayerAction) {
        if input == .click { defaults.set(action == .playPause, forKey: "clickPause") }
        defaults.set(action.rawValue, forKey: input.key)
    }

    func scroll(_ input: ScrollInput) -> ScrollAction {
        if let raw = defaults.string(forKey: input.key), let value = ScrollAction(rawValue: raw) { return value }
        switch input {
        case .wheel, .trackpad: return defaults.bool(forKey: "wheelSeek") ? .seek : .volume
        case .horizontalWheel, .horizontalTrackpad: return .seek
        case .pinch: return .zoom
        }
    }

    func setScroll(_ input: ScrollInput, to action: ScrollAction) {
        if input == .wheel {
            // Preserve legacy trackpad behaviour until the two axes are edited independently.
            if defaults.object(forKey: ScrollInput.trackpad.key) == nil {
                defaults.set(scroll(.trackpad).rawValue, forKey: ScrollInput.trackpad.key)
            }
            defaults.set(action == .seek, forKey: "wheelSeek")
        }
        defaults.set(action.rawValue, forKey: input.key)
    }

    func resetMouse() {
        for input in MouseInput.allCases { defaults.removeObject(forKey: input.key) }
        for input in ScrollInput.allCases { defaults.removeObject(forKey: input.key) }
        for key in ["clickPause", "wheelSeek", "naturalWheel"] {
            defaults.removeObject(forKey: key)
        }
    }
}
