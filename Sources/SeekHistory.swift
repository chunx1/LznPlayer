import Foundation

/// Only explicit jumps belong here, never background playback or automatic resume.
/// Do not serialize these positions, which can include files absent from history.
struct SeekHistory {
    struct Entry: Equatable {
        let file: URL
        let seconds: Double
        let duration: Double
        let paused: Bool
    }

    private var stack: [Entry] = []
    private var lastNudge: TimeInterval?
    var isEmpty: Bool { stack.isEmpty }

    mutating func record(_ entry: Entry, nudge: Bool = false,
                         now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard entry.duration.isFinite, entry.duration > 0, entry.seconds.isFinite else { return }
        defer { lastNudge = nudge ? now : nil }
        // One scroll gesture or held arrow can produce dozens of updates.
        if nudge, let lastNudge, now - lastNudge < 0.42, stack.last?.file == entry.file { return }
        if stack.last == entry { return }
        if stack.count == 40 { stack.removeFirst() }
        stack.append(entry)
    }

    mutating func pop(in playlist: [URL]) -> Entry? {
        lastNudge = nil
        while let entry = stack.popLast() {
            if playlist.contains(entry.file) { return entry }
        }
        return nil
    }

    mutating func clear() {
        stack.removeAll()
        lastNudge = nil
    }
}
