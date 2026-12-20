import Foundation

@main struct ClipMarkersTests {
    static func main() throws {
        times()
        try intervals()
        try persistence()
        print("Clip markers passed: timestamps, paired ranges, edits, cancellation, storage and private playback")
    }

    private static func times() {
        for (seconds, display) in [(0.0, "00:00.000"), (0.001, "00:00.001"), (59.999, "00:59.999"),
                                   (60, "01:00.000"), (3600, "01:00:00.000"), (3723.456, "01:02:03.456"),
                                   (359_999_999, "99999:59:59.000")] {
            precondition(MarkerTime.text(seconds) == display)
            precondition(MarkerTime.parse(display) == seconds)
        }
        precondition(MarkerTime.text(-1) == "00:00.000")
        precondition(MarkerTime.text(59.9999) == "01:00.000")
        precondition(MarkerTime.text(3599.9999) == "01:00:00.000")
        precondition(MarkerTime.parse("  1：02：03,250\n") == 3723.25)
        precondition(MarkerTime.parse("90:12") == 5412)
        precondition(MarkerTime.parse("123.5") == 123.5)
        for invalid in ["", "  ", ":", "1:", ":2", "1::2", "1:2:3:4", "-2", "01:-4", "2:60",
                        "1:60:00", "1.5:20", "1..2", "1e2", "nan", "inf", "100000:00:00", "360000000"] {
            precondition(MarkerTime.parse(invalid) == nil, "Accepted invalid timestamp \(invalid)")
        }
    }

    private static func expect(_ problem: MarkerTimeline.Problem, _ action: () throws -> Void) throws {
        do {
            try action()
            preconditionFailure("Expected \(problem)")
        } catch let error as MarkerTimeline.Problem {
            precondition(error == problem, "Expected \(problem), got \(error)")
        }
    }

    private static func intervals() throws {
        for duration in [Double.nan, .infinity, -1, 0] {
            var empty = MarkerTimeline(duration: duration)
            precondition(empty.duration == 0)
            try expect(.outside) { try empty.mark(at: 0, color: .red) }
        }

        var t = MarkerTimeline(duration: 10)
        // A start rounded to the final millisecond could never get a valid end.
        for time in [Double.nan, .infinity, -1, 9.9999, 10, 11] {
            try expect(.outside) { try t.mark(at: time, color: .blue) }
            precondition(t.points.isEmpty)
        }
        let start = try t.mark(at: 6, color: .orange)
        precondition(start.end == nil && start.length == nil && t.pending == start)
        try expect(.waiting) { try t.save(ClipMarker(time: 3, color: .gray)) }
        for invalid in [Double.nan, .infinity, -1, 3, 6, 6.0001, 10.001] {
            try expect(.end) { try t.mark(at: invalid, color: .red) }
            precondition(t.points == [start] && t.pending == start)
        }
        let last = try t.mark(at: 10, color: .green)
        precondition(last.id == start.id && last.color == .orange && last.time == 6)
        precondition(last.end == 10 && last.length == 4 && t.pending == nil)

        // Another pair can start before the first clip. Neither end is derived from the next start.
        try t.mark(at: 0, color: .blue)
        let first = try t.mark(at: 2, color: .purple)
        try t.mark(at: 1, color: .gray)
        let middle = try t.mark(at: 7, color: .yellow)
        precondition(t.points == [first, middle, last] && Set(t.points.map(\.id)).count == 3)
        precondition(first.color == .blue && middle.color == .gray && first.end == 2 && middle.end == 7)
        var edit = first
        edit.title = "镜头 · 片尾"
        edit.time = 9.999
        edit.color = .green
        try expect(.end) { try t.save(edit) }
        precondition(t.points == [first, middle, last])
        edit.end = 10
        try t.save(edit)
        precondition(t.points == [middle, last, edit] && t.pending == nil)

        let cancelled = try t.mark(at: 5, color: .purple)
        t.remove(cancelled.id)
        t.remove(cancelled.id)
        precondition(t.pending == nil && t.points == [middle, last, edit])
        t.remove(last.id)
        precondition(t.points == [middle, edit])
        let restored = MarkerTimeline(duration: 8, points: [last, start, cancelled, middle, edit])
        precondition(restored.points == [middle, start] && restored.pending == start)
    }

    private static func persistence() throws {
        // Use a unique preferences domain and fictional URLs. No source media is opened.
        let suite = "test.LznPlayer.ClipMarkers.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func snapshot() -> [String: Data] {
            let entries = defaults.persistentDomain(forName: suite) ?? [:]
            return entries as! [String: Data]
        }
        let a = URL(fileURLWithPath: "/mock/A/素材.mp4", isDirectory: false)
        let equivalent = URL(fileURLWithPath: "/mock/A/sub/../素材.mp4", isDirectory: false)
        let b = URL(fileURLWithPath: "/mock/B/素材.mp4", isDirectory: false)
        let store = MarkerStore(defaults: defaults)
        try expect(.outside) { try store.update { try $0.mark(at: 0, color: .blue) } }
        store.load(a, duration: 90, temporary: false)
        try store.update { try $0.mark(at: 15, color: .purple) }
        let pending = store.timeline.pending!
        let initial = snapshot()
        precondition(initial.count == 1 && !initial.keys.first!.contains("素材"))
        // A failed transaction must discard even changes made before the failing call.
        try expect(.outside) {
            try store.update {
                $0.remove(pending.id)
                try $0.mark(at: 90, color: .red)
            }
        }
        precondition(store.timeline.pending == pending && snapshot() == initial)

        store.load(b, duration: 60, temporary: false)
        precondition(store.timeline.points.isEmpty)
        try store.update { try $0.mark(at: 2, color: .yellow) }
        let bStart = store.timeline.pending!
        store.load(equivalent, duration: 90, temporary: false)
        precondition(store.file == a && store.timeline.pending == pending)
        try store.update { try $0.mark(at: 35, color: .red) }
        var completed = store.timeline.points[0]
        precondition(completed.id == pending.id && completed.color == .purple)
        completed.title = "片段 A"
        completed.end = 32
        try store.update { try $0.save(completed) }
        let regular = snapshot()
        precondition(regular.count == 2)

        store.load(a, duration: 90, temporary: true)
        precondition(store.isTemporary && store.timeline.points.isEmpty)
        try store.update { try $0.mark(at: 5, color: .blue) }
        let privateStart = store.timeline.pending!
        store.load(b, duration: 60, temporary: true)
        precondition(store.timeline.points.isEmpty)
        try store.update { try $0.mark(at: 0, color: .green) }
        store.load(a, duration: 90, temporary: true)
        precondition(store.timeline.pending == privateStart)
        try store.update { try $0.mark(at: 6, color: .red) }
        precondition(store.timeline.points[0].id == privateStart.id && snapshot() == regular)

        // A new player sees only regular edits. Leaving private playback erases its temporary session.
        let reloaded = MarkerStore(defaults: defaults)
        reloaded.load(a, duration: 90, temporary: false)
        precondition(reloaded.timeline.points == [completed])
        store.load(b, duration: 60, temporary: false)
        precondition(!store.isTemporary && store.timeline.points == [bStart])
        for url in [a, b] {
            store.load(url, duration: 90, temporary: true)
            precondition(store.timeline.points.isEmpty && snapshot() == regular)
        }
        store.load(b, duration: 60, temporary: false)
        try store.update { $0.remove(bStart.id) }
        precondition(snapshot().count == 1)
        store.load(a, duration: 90, temporary: false)
        precondition(store.timeline.points == [completed])
        let key = snapshot().keys.first!
        defaults.set(Data("corrupt".utf8), forKey: key)
        store.load(a, duration: 90, temporary: false)
        precondition(store.timeline.points.isEmpty)
        store.load(nil, duration: 0, temporary: false)
        precondition(store.file == nil && store.timeline.points.isEmpty)
    }
}
