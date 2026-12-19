import AppKit

extension DropIntegration {
    @MainActor static func checkPlaybackOrder(_ player: PlayerController, _ first: URL, _ second: URL) {
        let defaults = player.defaults, bar = player.bar, engine = player.engine
        let keys = ["autoNext", "playback.repeat", "playback.shuffle", "resume", "playback.intro", "playback.outro"]
        let saved = keys.map { ($0, defaults.object(forKey: $0)) }
        defer {
            player.stop()
            for (key, value) in saved { defaults.set(value, forKey: key) }
            player.shuffle = ShuffleQueue()
            player.updatePlaybackOrder()
        }
        for key in ["autoNext", "playback.shuffle", "resume"] { defaults.set(false, forKey: key) }
        defaults.set(0, forKey: "playback.intro")
        defaults.set(0, forKey: "playback.outro")
        defaults.set(RepeatMode.off.rawValue, forKey: "playback.repeat")
        player.updatePlaybackOrder()

        let autoTitle = "播完自动播放下一项"
        func choose(_ title: String, in kind: MenuKind = .order) {
            let item = player.menu(kind).item(withTitle: title)!
            precondition(item.isEnabled && NSApp.sendAction(item.action!, to: item.target, from: item))
        }
        func check(_ mode: RepeatMode, next: Bool, shuffle: Bool = false) {
            let order = player.menu(.order)
            precondition(player.repeatMode == mode && player.autoNext == next)
            precondition(bar.autoNext.image != nil && bar.repeatButton.image != nil)
            precondition(bar.autoNext.highlightedAction == next && bar.repeatButton.highlightedAction == (mode != .off))
            for menu in [order, player.menu(.preferences)] {
                precondition(menu.item(withTitle: autoTitle)!.state == (next ? .on : .off))
            }
            for candidate in [RepeatMode.list, .one] {
                precondition(order.item(withTitle: candidate.title)!.state == (mode == candidate ? .on : .off))
            }
            precondition(order.item(withTitle: "随机播放")!.state == (shuffle ? .on : .off))
        }
        func waitForStart(_ file: URL) {
            wait("Expected playback from the start of \(file.lastPathComponent)") {
                player.loaded && player.active == file && player.library.current == file && !player.ended &&
                    engine.getString("pause") == "no" && (0.01..<3).contains(engine.getDouble("time-pos"))
            }
        }
        // Exercise the real mpv EOF callback, without waiting for the entire clip.
        func playTail() {
            player.pause(true)
            let target = player.duration - 0.25
            player.seek(to: target)
            wait("Seek near the end did not settle") {
                engine.getString("seeking") == "no" && abs(engine.getDouble("time-pos") - target) < 0.03
            }
            player.pause(false)
        }

        player.open([first, second])
        waitForStart(first)
        check(.off, next: false)
        playTail()
        wait("Disabled auto-next should keep the current file at EOF") {
            player.ended && player.active == first && engine.getString("eof-reached") == "yes"
        }
        bar.autoNext.performClick(nil)
        check(.off, next: true)
        playTail()
        waitForStart(second)
        bar.repeatButton.performClick(nil)
        check(.list, next: true)
        playTail()
        waitForStart(first)
        bar.repeatButton.performClick(nil)
        check(.one, next: false)
        playTail()
        waitForStart(first)
        bar.repeatButton.performClick(nil)
        check(.off, next: true)

        choose(autoTitle, in: .preferences)
        check(.off, next: false)
        choose("列表循环")
        check(.list, next: true)
        choose("随机播放")
        check(.list, next: true, shuffle: true)
        choose("单个循环")
        check(.one, next: false)
        choose("随机播放")
        check(.off, next: false, shuffle: true)
        choose("顺序播放")
        check(.off, next: true)
        bar.repeatButton.performClick(nil)
        bar.autoNext.performClick(nil)
        check(.off, next: false)
        precondition(player.active == first && !player.window.isVisible)
        print("Playback order passed: buttons, menus, EOF stop, auto-next, list wrap, single repeat and shuffle")
    }
}
