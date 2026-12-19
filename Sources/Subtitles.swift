import AppKit

extension PlayerController {
    func applySubtitleStyle() {
        let values = [
            ("sub-font", defaults.string(forKey: "subtitle.font") ?? "sans-serif"),
            ("sub-font-size", String(defaults.integer(forKey: "subtitle.size"))),
            ("sub-color", defaults.string(forKey: "subtitle.color") ?? "#FFFFFF"),
            ("sub-border-size", String(defaults.integer(forKey: "subtitle.border"))),
            ("sub-ass-override", defaults.bool(forKey: "subtitle.override") ? "force" : "scale"),
            ("sub-auto", defaults.bool(forKey: "subtitle.autoMatch") ? "fuzzy" : "no"),
            ("secondary-sub-pos", String(min(100, max(0, defaults.integer(forKey: "subtitle.secondPosition"))))),
            ("slang", SubtitleOptions.languageList(defaults.string(forKey: "subtitle.language") ?? "auto"))
        ]
        for (key, value) in values where engine.getString(key) != value {
            if !engine.setString(key, value: value) { ui.show("当前引擎不支持此字幕设置") }
        }
        if !defaults.bool(forKey: "subtitle.dual"), engine.getString("secondary-sid") != "no" {
            engine.setString("secondary-sid", value: "no")
        }
        placeSubtitles()
    }

    func setSubtitleOption(_ key: String, _ value: Any) {
        defaults.set(value, forKey: key)
        applySubtitleSettings(changed: key)
    }

    func applySubtitleSettings(changed key: String?) {
        applySubtitleStyle()
        guard loaded else { return }
        if key == "subtitle.language", defaults.string(forKey: "subtitle.language") == "auto" {
            engine.setString("sid", value: "auto")
        }
        if key == nil || key == "subtitle.language" || key == "subtitle.dual" || key == "subtitle.secondLanguage" {
            choosePreferredSubtitle()
            if key == "subtitle.dual", defaults.bool(forKey: "subtitle.dual") {
                if engine.getString("secondary-sid") == "no" {
                    ui.show("双字幕需要两条不同的字幕轨道")
                } else {
                    setSubtitleVisibility(true)
                }
            }
        }
    }

    func adjustSubtitleStyle(_ action: PlayerAction) {
        let size = action == .subtitleLarger || action == .subtitleSmaller
        let key = size ? "subtitle.size" : "subtitle.offset"
        let change = (action == .subtitleLarger || action == .subtitleUp) ? 5 : -5
        let value = min(size ? 110 : 85, max(size ? 20 : 0, defaults.integer(forKey: key) + change))
        setSubtitleOption(key, value)
        ui.show(size ? "字幕字号  \(value)" : "字幕上移  \(value)%")
    }

    private var subtitleTracks: [SubtitleOptions.Track] {
        guard loaded else { return [] }
        let stem = active?.deletingPathExtension().lastPathComponent ?? ""
        return (0..<Int(number("track-list/count"))).compactMap { index in
            let prefix = "track-list/\(index)/"
            guard engine.getString(prefix + "type") == "sub",
                  let id = engine.getString(prefix + "id") else { return nil }
            let lang = engine.getString(prefix + "lang") ?? ""
            var title = engine.getString(prefix + "title") ?? ""
            if let path = engine.getString(prefix + "external-filename") {
                // Remove the film's own title before inferring language from
                // filename suffixes such as ".zh-Hant.srt" or ".eng.ass".
                let file = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
                if !stem.isEmpty && file.hasPrefix(stem) {
                    title = String(file.dropFirst(stem.count))
                } else { title += " " + file }
            }
            return SubtitleOptions.Track(id: id, tag: lang, title: title)
        }
    }

    private func setSubtitleVisibility(_ visible: Bool) {
        let value = visible ? "yes" : "no"
        engine.setString("sub-visibility", value: value)
        engine.setString("secondary-sub-visibility", value: value)
    }

    func choosePreferredSubtitle() {
        let tracks = subtitleTracks
        guard !tracks.isEmpty else { return }
        let firstLanguage = defaults.string(forKey: "subtitle.language") ?? "auto"
        let secondLanguage = defaults.string(forKey: "subtitle.secondLanguage") ?? "en"
        let dual = defaults.bool(forKey: "subtitle.dual")
        let current = engine.getString("sid")
        let preferred = SubtitleOptions.best(tracks, language: firstLanguage)
        var first = preferred ?? tracks.first { $0.id == current }?.id
        if dual {
            // If the main language is automatic, leave the requested second
            // language available even when mpv selected it as the default.
            let reserved = SubtitleOptions.best(tracks, language: secondLanguage)
            if preferred == nil && (first == nil || first == reserved) {
                first = tracks.first { $0.id != reserved }?.id
            }
            first = first ?? tracks.first?.id
        }
        guard let first else { return }
        assignSubtitleTracks(tracks, primary: first)
    }

    private func assignSubtitleTracks(_ tracks: [SubtitleOptions.Track], primary: String, second: String? = nil) {
        var secondary = "no"
        if defaults.bool(forKey: "subtitle.dual") {
            let language = defaults.string(forKey: "subtitle.secondLanguage") ?? "en"
            secondary = second ?? SubtitleOptions.best(tracks, language: language, excluding: primary)
                ?? tracks.first { $0.id != primary }?.id ?? "no"
        }
        // A track cannot be active in both slots, even temporarily during a swap.
        if engine.getString("secondary-sid") == primary {
            engine.setString("secondary-sid", value: "no")
        }
        if engine.getString("sid") != primary { engine.setString("sid", value: primary) }
        if engine.getString("secondary-sid") != secondary {
            engine.setString("secondary-sid", value: secondary)
        }
        let visibility = engine.getString("sub-visibility") ?? "yes"
        engine.setString("secondary-sub-visibility", value: visibility)
    }

    func selectSubtitleTrack(_ id: String, secondary: Bool = false) {
        if secondary && id == "no" {
            setSubtitleOption("subtitle.dual", false)
            return
        }
        let tracks = subtitleTracks
        guard let track = tracks.first(where: { $0.id == id }) else { return }
        if secondary && tracks.count < 2 {
            ui.show("请先载入另一条字幕轨道")
            return
        }
        let oldPrimary = engine.getString("sid")
        let oldSecond = engine.getString("secondary-sid")
        let previous = secondary ? oldSecond : oldPrimary
        let opposite = secondary ? oldPrimary : oldSecond
        let swapping = id == opposite
        let partnerID = swapping ? previous : opposite
        let partner = tracks.first { $0.id == partnerID && $0.id != id }

        if secondary {
            defaults.set(true, forKey: "subtitle.dual")
            if let main = partner ?? tracks.first(where: { $0.id != id }) {
                assignSubtitleTracks(tracks, primary: main.id, second: id)
            }
        } else {
            assignSubtitleTracks(tracks, primary: id, second: partner?.id)
        }
        if defaults.bool(forKey: "subtitle.rememberLanguage") && !library.isPrivateSession {
            rememberSubtitleLanguage(track, secondary: secondary)
            if swapping, let partner { rememberSubtitleLanguage(partner, secondary: !secondary) }
        }
        setSubtitleVisibility(true)
    }

    private func rememberSubtitleLanguage(_ track: SubtitleOptions.Track, secondary: Bool) {
        let key = secondary ? "subtitle.secondLanguage" : "subtitle.language"
        guard let language = track.language(previous: defaults.string(forKey: key)) else { return }
        defaults.set(language, forKey: key)
        if !secondary { engine.setString("slang", value: SubtitleOptions.languageList(language)) }
    }

    private func externalSubtitleID(_ url: URL) -> String? {
        let target = url.standardizedFileURL.resolvingSymlinksInPath().path
        for index in 0..<Int(number("track-list/count")) {
            let prefix = "track-list/\(index)/"
            guard engine.getString(prefix + "type") == "sub",
                  let path = engine.getString(prefix + "external-filename") else { continue }
            if URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path == target {
                return engine.getString(prefix + "id")
            }
        }
        return nil
    }

    @discardableResult
    func addSubtitle(_ url: URL) -> Bool {
        guard loaded else { return false }
        // Auto-matching may already have loaded a dropped sidecar, even in
        // the second slot. Reuse its ID so the normal slot swap still runs.
        let id: String
        if let existing = externalSubtitleID(url) {
            id = existing
        } else if engine.command(["sub-add", url.path, "select"]), let added = engine.getString("sid") {
            id = added
        } else {
            ui.show("未能载入字幕")
            return false
        }
        selectSubtitleTrack(id)
        ui.show("已载入  \(url.lastPathComponent)")
        return true
    }

    func adjustSubtitle(_ offset: Double) {
        let delay = offset == 0 ? 0 : number("sub-delay") + offset
        // The second slot has its own clock, even while dual mode is off.
        engine.setString("sub-delay", value: String(delay))
        engine.setString("secondary-sub-delay", value: String(delay))
        ui.show(String(format: "字幕延迟  %+.1f 秒", delay))
    }

    func cycleTrack(subtitle: Bool) {
        guard loaded else { return }
        let property = subtitle ? "sid" : "aid"
        let selected = engine.getString(property)
        var tracks = [(String, String)]()
        for i in 0..<Int(number("track-list/count")) {
            let track = "track-list/\(i)/"
            guard engine.getString(track + "type") == (subtitle ? "sub" : "audio"),
                  let id = engine.getString(track + "id") else { continue }
            let name = engine.getString(track + "title") ?? engine.getString(track + "lang") ?? "轨道 \(id)"
            tracks.append((id, name))
        }
        guard !tracks.isEmpty else { ui.show("没有可用轨道"); return }
        let index = ((tracks.firstIndex { $0.0 == selected } ?? -1) + 1) % tracks.count
        if subtitle { selectSubtitleTrack(tracks[index].0) }
        else { engine.setString(property, value: tracks[index].0) }
        ui.show(tracks[index].1)
    }
}
