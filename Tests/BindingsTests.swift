import AppKit

@main
enum BindingsTests {
    static func main() {
        let suite = "local.motplayer.binding-tests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.register(defaults: ["clickPause": false, "wheelSeek": false, "naturalWheel": false])
        let fresh = InputBindings(defaults: defaults)
        precondition(fresh.action(for: .click) == .none)
        precondition(fresh.action(for: .doubleClick) == .playPause)
        precondition(fresh.action(for: .doubleClick, onWelcomeScreen: true) == .open)
        precondition(fresh.action(for: .click, onWelcomeScreen: true) == .none)
        defaults.set(true, forKey: "clickPause")
        precondition(fresh.action(for: .click) == .playPause)
        precondition(fresh.action(for: .click, onWelcomeScreen: true) == .none)
        defaults.set("mute", forKey: "mouse.click")
        defaults.set("fullScreen", forKey: "mouse.doubleClick")
        let upgraded = InputBindings(defaults: defaults)
        precondition(upgraded.action(for: .click) == .mute)
        precondition(upgraded.action(for: .doubleClick) == .fullScreen)
        precondition(upgraded.action(for: .doubleClick, onWelcomeScreen: true) == .open)
        upgraded.resetMouse()
        defaults.set(false, forKey: "clickPause")
        defaults.set(true, forKey: "wheelSeek")
        defaults.set(35, forKey: "volume")
        let bindings = InputBindings(defaults: defaults)
        let exposed = PlayerAction.groups.flatMap { $0.1 }
        precondition(exposed.count == PlayerAction.allCases.count - 1)
        precondition(Set(exposed) == Set(PlayerAction.allCases).subtracting([.none]))
        precondition(Set(exposed.map(\.title)).count == exposed.count)
        for action in exposed {
            for chord in bindings.chords(for: action) {
                precondition(!chord.reserved && bindings.action(for: chord) == action)
                precondition(!chord.label.isEmpty)
            }
        }
        precondition(bindings.action(for: .click) == .none)
        precondition(bindings.action(for: .doubleClick) == .playPause)
        precondition(bindings.action(for: .middleClick) == .mute)
        precondition(bindings.action(for: .rightClick) == .menu)
        precondition(bindings.scroll(.wheel) == .seek && bindings.scroll(.trackpad) == .seek)
        precondition(bindings.scroll(.pinch) == .zoom)
        precondition(bindings.scroll(.horizontalTrackpad) == .seek)
        precondition(bindings.action(for: KeyChord("i", [.option, .command])) == .feedback)
        precondition(!PlayerAction.feedback.allowsRepeat)
        precondition(bindings.action(for: KeyChord("b")) == .markClip && !PlayerAction.markClip.allowsRepeat)
        precondition(bindings.action(for: KeyChord("b", .shift)) == .markers && !PlayerAction.markers.allowsRepeat)
        precondition(bindings.action(for: KeyChord("z", .command)) == .undoSeek)
        precondition(bindings.action(for: KeyChord("t", .command)) == .duplicateTab)
        precondition(bindings.action(for: KeyChord("t", [.option, .command])) == .pin)
        precondition(bindings.action(for: KeyChord("\t")) == .info)
        precondition(bindings.action(for: KeyChord("\t", .control)) == .nextTab)
        precondition(bindings.action(for: KeyChord("\t", [.control, .shift])) == .previousTab)
        precondition(bindings.shortcut(for: .nextTab)?.key == "\t")
        precondition(bindings.shortcut(for: .previousTab)?.key == "\u{19}")
        for action in [PlayerAction.info, .nextTab, .previousTab] {
            let key = bindings.shortcut(for: action)!
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: key.flags,
                                         timestamp: 0, windowNumber: 0, context: nil, characters: key.key,
                                         charactersIgnoringModifiers: key.key, isARepeat: false, keyCode: 48)!
            precondition(bindings.action(for: event) == action)
        }
        precondition(bindings.assign(KeyChord("w", .command), to: .nextTab) == .reserved)
        // Existing custom keys win even when a new default uses the same key.
        let userKeys = ["mute": [KeyChord("t", [.option, .command]), KeyChord("\t", .control)]]
        defaults.set(try! JSONEncoder().encode(userKeys), forKey: "keyboardBindings")
        let userBindings = InputBindings(defaults: defaults)
        precondition(userBindings.action(for: KeyChord("\t", .control)) == .mute)
        precondition(userBindings.action(for: KeyChord("t", [.option, .command])) == .mute)
        precondition(userBindings.shortcut(for: .pin) == nil && userBindings.shortcut(for: .nextTab) == nil)
        userBindings.resetKeyboard()
        precondition(bindings.action(for: KeyChord("Z", .capsLock)) == .normalSpeed)
        precondition(bindings.action(for: KeyChord("\u{F703}", [.numericPad, .function])) == .forward)
        precondition(bindings.action(for: KeyChord("\u{F703}", .control)) == .forward30)
        precondition(bindings.action(for: KeyChord("\u{F703}", .shift)) == .forward1)
        precondition(bindings.action(for: KeyChord("\u{F703}", .option)) == .forward10)
        precondition(bindings.label(for: .preferences) == "F5" && bindings.label(for: .playlist) == "F6")
        // Exercise the event path used for both recording and playback.
        // No events are sent to any window.
        let codes: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
                               105, 107, 113, 106, 64, 79, 80, 90]
        let functionKeys = codes.enumerated().map { index, code in
            let key = String(UnicodeScalar(0xF704 + index)!)
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .function,
                                         timestamp: 0, windowNumber: 0, context: nil, characters: key,
                                         charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
            let chord = KeyChord(event)!
            precondition(chord.label == "F\(index + 1)")
            return chord
        }
        precondition(Set(functionKeys).count == codes.count)
        precondition(bindings.action(for: functionKeys[7]) == .hidePlayer)
        precondition(bindings.assign(functionKeys[0], to: .mute) == .assigned)
        precondition(bindings.assign(functionKeys[1], to: .subtitles) == .assigned)
        precondition(bindings.assign(functionKeys[1], to: .mute) == .conflict(.subtitles))
        let reloaded = InputBindings(defaults: defaults)
        precondition(reloaded.action(for: functionKeys[0]) == .mute)
        precondition(reloaded.action(for: functionKeys[1]) == .subtitles)
        precondition(reloaded.action(for: functionKeys[7]) == .hidePlayer)
        let old = ["mute": [KeyChord("\u{10}"), KeyChord("j")]]
        defaults.set(try! JSONEncoder().encode(old), forKey: "keyboardBindings")
        let legacy = InputBindings(defaults: defaults)
        precondition(legacy.chords(for: .mute).first?.label == "请重新录入")
        precondition(legacy.shortcut(for: .mute)?.key == "j" && legacy.label(for: .mute) == "J")
        precondition(legacy.assign(functionKeys[0], to: .mute) == .assigned)
        precondition(legacy.chords(for: .mute) == [functionKeys[0], KeyChord("j")])
        bindings.resetKeyboard()
        precondition(bindings.action(for: KeyChord("h", .option)) == .subtitles)
        precondition(bindings.assign(KeyChord("q", .command), to: .mute) == .reserved)
        let space = KeyChord(" ")
        precondition(bindings.assign(space, to: .mute) == .conflict(.playPause))
        precondition(bindings.action(for: space) == .playPause && bindings.label(for: .mute) == "M")
        precondition(bindings.assign(space, to: .mute, replace: true) == .assigned)
        precondition(bindings.shortcut(for: .playPause) == nil)
        let alternate = KeyChord("a", [.option, .command])
        bindings.assign(alternate, to: .mute, slot: 1)
        bindings.assign(nil, to: .mute)
        precondition(bindings.shortcut(for: .mute)?.key == "a")
        precondition(bindings.shortcut(for: .mute)?.flags == [.option, .command])
        precondition(bindings.action(for: space) == nil)
        bindings.assign(KeyChord("v"), to: .audioNext)
        bindings.setMouse(.middleClick, to: .menu)
        bindings.setMouse(.backButton, to: .undoSeek)
        bindings.setMouse(.click, to: .previous)
        bindings.setMouse(.doubleClick, to: .none)
        bindings.setScroll(.wheel, to: .speed)
        precondition(bindings.scroll(.trackpad) == .seek)
        bindings.setScroll(.horizontalWheel, to: .none)
        bindings.setScroll(.pinch, to: .playlist)

        let saved = InputBindings(defaults: defaults)
        precondition(saved.action(for: alternate) == .mute)
        precondition(saved.action(for: space) == nil)
        precondition(saved.action(for: KeyChord("v")) == .audioNext)
        precondition(saved.action(for: .middleClick) == .menu)
        precondition(saved.action(for: .backButton) == .undoSeek)
        precondition(saved.action(for: .click) == .previous)
        precondition(saved.action(for: .doubleClick) == .none)
        precondition(saved.action(for: .doubleClick, onWelcomeScreen: true) == .none)
        precondition(saved.scroll(.wheel) == .speed)
        precondition(saved.scroll(.horizontalWheel) == .none)
        precondition(saved.scroll(.pinch) == .playlist)
        saved.resetKeyboard()
        precondition(saved.action(for: space) == .playPause)
        precondition(saved.action(for: alternate) == nil)
        precondition(saved.action(for: .click) == .previous)
        saved.resetMouse()
        precondition(saved.action(for: .click) == .none)
        precondition(saved.action(for: .doubleClick) == .playPause)
        precondition(saved.action(for: .middleClick) == .mute)
        precondition(saved.scroll(.wheel) == .volume)
        precondition(saved.scroll(.trackpad) == .volume)
        precondition(saved.scroll(.pinch) == .zoom)
        precondition(defaults.integer(forKey: "volume") == 35)
        print("Bindings tests passed (\(exposed.count) actions).")
    }
}
