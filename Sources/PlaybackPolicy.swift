import Foundation

enum RepeatMode: String {
    case off, list, one

    var next: Self {
        switch self {
        case .off: return .list
        case .list: return .one
        case .one: return .off
        }
    }

    var title: String {
        switch self {
        case .off: return "关闭循环"
        case .list: return "列表循环"
        case .one: return "单个循环"
        }
    }

    var icon: String { self == .one ? "repeat.1" : "repeat" }
}

/// Walk a shuffled queue without repeating an item, even after going back.
struct ShuffleQueue {
    private var played: [URL] = []
    private var upcoming: [URL] = []
    private var snapshot = Set<URL>()
    private var expected: URL?

    mutating func adjacent(_ step: Int, items: [URL], current: URL?, wrap: Bool) -> Int? {
        guard let current, items.contains(current) else { return items.indices.first }
        let available = Set(items)
        if expected != current || snapshot != available {
            played = []
            upcoming = items.filter { $0 != current }.shuffled()
            snapshot = available
            expected = current
        }
        if step < 0 {
            guard let past = played.popLast() else { return nil }
            upcoming.append(current)
            expected = past
            return items.firstIndex(of: past)
        }
        if upcoming.isEmpty && wrap {
            played = []
            upcoming = items.filter { $0 != current }.shuffled()
            if items.count == 1 { return 0 }
        }
        guard let next = upcoming.popLast() else { return nil }
        played.append(current)
        expected = next
        return items.firstIndex(of: next)
    }
}

struct PlaybackTrim {
    let intro: Double
    let outro: Double
    init(duration: Double, intro: Double, outro: Double) {
        let valid = duration.isFinite && duration > intro + outro + 1
        self.intro = valid ? max(0, intro) : 0
        self.outro = valid ? max(0, outro) : 0
    }
}
