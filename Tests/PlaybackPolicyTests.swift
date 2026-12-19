import Foundation

@main struct PlaybackPolicyTests {
    static func main() {
        let files = (0..<40).map { URL(fileURLWithPath: "/tmp/episode\($0).mkv") }
        for _ in 0..<50 {
            var order = ShuffleQueue()
            var seen = Set([0])
            var index = 0
            for _ in 1..<files.count {
                let next = order.adjacent(1, items: files, current: files[index], wrap: false)!
                precondition(seen.insert(next).inserted)
                precondition(order.adjacent(-1, items: files, current: files[next], wrap: false) == index)
                precondition(order.adjacent(1, items: files, current: files[index], wrap: false) == next)
                index = next
            }
            precondition(order.adjacent(1, items: files, current: files[index], wrap: false) == nil)
            precondition(order.adjacent(1, items: files, current: files[index], wrap: true) != index)
            precondition(order.adjacent(1, items: [], current: nil, wrap: false) == nil)
        }
        precondition(PlaybackTrim(duration: 30, intro: 60, outro: 20).intro == 0)
        precondition(PlaybackTrim(duration: 40, intro: 30, outro: 10).outro == 0)
        precondition(PlaybackTrim(duration: 180, intro: 30, outro: 10).outro == 10)
        print("PlaybackPolicy tests passed")
    }
}
