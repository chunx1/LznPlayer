import Foundation

enum SubtitleOptions {
    static let defaults: [String: Any] = [
        "subtitle.font":"sans-serif", "subtitle.size":55, "subtitle.color":"#FFFFFF",
        "subtitle.border":3, "subtitle.offset":0, "subtitle.language":"auto",
        "subtitle.override":false, "subtitle.autoMatch":true, "subtitle.rememberLanguage":false,
        "subtitle.dual":false, "subtitle.secondLanguage":"en", "subtitle.secondPosition":0
    ]
    static let languages = [("自动", "auto"), ("简体中文", "zh-Hans"), ("繁體中文", "zh-Hant"),
                            ("英语", "en"), ("日语", "ja"), ("韩语", "ko"), ("法语", "fr"),
                            ("德语", "de"), ("西班牙语", "es")]
    static let codes = [
        "zh-Hans":["zh-hans","zh-cn","zh-sg","chs","zhs","sc"],
        "zh-Hant":["zh-hant","zh-tw","zh-hk","cht","zht","tc"],
        "zh":["zh","zho","chi","cmn"], "en":["en","eng"], "ja":["ja","jpn","jp"],
        "ko":["ko","kor"], "fr":["fr","fre","fra"], "de":["de","ger","deu"], "es":["es","spa"]
    ]
    static let names = [
        "zh-Hans":["简体","簡體","简中","簡中","简英","simplified"],
        "zh-Hant":["繁體","繁体","繁中","繁英","traditional"],
        "zh":["中文","汉语","漢語","chinese"], "en":["英语","英文","英語","english"],
        "ja":["日语","日文","日語","japanese"], "ko":["韩语","韩文","韓語","korean"],
        "fr":["法语","french"], "de":["德语","german"], "es":["西班牙语","spanish"]
    ]

    static func languageList(_ preference: String) -> String {
        var list = codes[preference] ?? []
        if preference.hasPrefix("zh-") { list += codes["zh"]! }
        return list.joined(separator: ",")
    }

    /// A specific script beats an unqualified Chinese tag. If the file only
    /// has a different language, preserve the decoder's own track selection.
    static func rank(_ preference: String, tag: String, title: String) -> Int {
        guard preference != "auto" else { return 0 }
        let lang = tag.lowercased().replacingOccurrences(of: "_", with: "-")
        let label = title.lowercased()
        let tokens = label.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        var words = Set(tokens)
        for (left, right) in zip(tokens, tokens.dropFirst()) {
            words.insert(left + "-" + right)
        }
        func matches(_ key: String) -> Bool {
            let tags = codes[key] ?? []
            return tags.contains { lang == $0 || lang.hasPrefix($0 + "-") || words.contains($0) }
                || (names[key] ?? []).contains { label.contains($0) }
        }
        if matches(preference) { return 3 }
        if preference.hasPrefix("zh-") {
            if matches(preference == "zh-Hans" ? "zh-Hant" : "zh-Hans") { return 1 }
            if matches("zh") { return 2 }
        }
        return 0
    }

    struct Track {
        let id: String
        let tag: String
        let title: String

        func score(_ language: String) -> Int {
            SubtitleOptions.rank(language, tag: tag, title: title)
        }

        // Store a language preference, never a per-file numeric stream ID.
        func language(previous: String?) -> String? {
            let known = SubtitleOptions.languages.map { $0.1 }.filter { $0 != "auto" }
            if let match = known.first(where: { score($0) == 3 }) { return match }
            guard score("zh-Hans") == 2 else { return nil }
            return previous == "zh-Hant" ? "zh-Hant" : "zh-Hans"
        }
    }

    static func best(_ tracks: [Track], language: String, excluding: String? = nil) -> String? {
        var best = 0
        var selected: String?
        for track in tracks where track.id != excluding {
            let score = track.score(language)
            if score > best { best = score; selected = track.id }
        }
        return selected
    }
}
