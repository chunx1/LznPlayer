import Foundation

@main
struct SubtitleOptionsTests {
    static func main() {
        let rank = SubtitleOptions.rank
        precondition(rank("auto", "zho", "简体中文") == 0)
        precondition(rank("zh-Hans", "zh_CN", "") == 3)
        precondition(rank("zh-Hans", "zho", "繁體中文") == 1)
        precondition(rank("zh-Hans", "chi", "中文") == 2)
        precondition(rank("zh-Hant", "und", "繁中 英文") == 3)
        precondition(rank("zh-Hant", "zh-Hans", "中文") == 1)
        precondition(rank("en", "eng", "") == 3)
        precondition(rank("en", "und", "french") == 0)
        precondition(rank("ja", "jpn", "") == 3)
        precondition(SubtitleOptions.languageList("auto").isEmpty)
        print("SubtitleOptions tests passed")
    }
}
