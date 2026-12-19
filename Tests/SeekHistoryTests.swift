import Foundation

@main
struct SeekHistoryTests {
    static func main() {
        let a = URL(fileURLWithPath: "/tmp/a.mp4")
        let b = URL(fileURLWithPath: "/tmp/b.mp4")
        var history = SeekHistory()
        let here = SeekHistory.Entry(file: a, seconds: 451, duration: 8100, paused: true)
        let there = SeekHistory.Entry(file: b, seconds: 3, duration: 5, paused: false)
        history.record(here)
        history.record(there)
        precondition(history.pop(in: [a, b]) == there)
        precondition(history.pop(in: [a, b]) == here)
        precondition(history.isEmpty)
        history.record(here, nudge: true, now: 10)
        for i in 1...20 {
            history.record(.init(file: a, seconds: 451 + Double(i), duration: 8100, paused: true),
                           nudge: true, now: 10 + Double(i) * 0.1)
        }
        history.record(there, nudge: true, now: 12.1)
        precondition(history.pop(in: [a]) == here)
        precondition(history.isEmpty)
        history.record(there)
        history.clear()
        precondition(history.pop(in: [a, b]) == nil)
        print("SeekHistory tests passed")
    }
}
