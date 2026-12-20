import Foundation
import CryptoKit

struct ClipMarker: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var time: Double
    var color: MarkerColor
    var title: String = ""
    var end: Double?
    var length: Double? { end.map { $0 - time } }

    init(time: Double, color: MarkerColor) {
        self.id = UUID()
        self.time = time
        self.color = color
    }
}

enum MarkerTime {
    static func text(_ value: Double) -> String {
        let ms = Int((max(0, min(value, 359_999_999)) * 1000).rounded())
        let s = ms / 1000
        let hour = s >= 3600 ? String(format: "%02d:", s / 3600) : ""
        return hour + String(format: "%02d:%02d.%03d", s / 60 % 60, s % 60, ms % 1000)
    }

    static func parse(_ raw: String) -> Double? {
        let tokens = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":").replacingOccurrences(of: ",", with: ".")
            .split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(tokens.count) else { return nil }
        var seconds = 0.0
        for (index, token) in tokens.enumerated() {
            let decimal = index == tokens.count - 1
            guard token.allSatisfy({ $0.isNumber || ($0 == "." && decimal) }),
                  let n = Double(token), n.isFinite, n >= 0, index == 0 || n < 60 else { return nil }
            seconds = seconds * 60 + n
        }
        return seconds <= 359_999_999 ? seconds : nil
    }
}

struct MarkerTimeline: Equatable {
    private(set) var points: [ClipMarker] = []
    let duration: Double

    init(duration: Double, points: [ClipMarker] = []) {
        self.duration = duration.isFinite ? max(0, duration) : 0
        for point in points { try? save(point) }
    }

    var pending: ClipMarker? { points.first { $0.end == nil } }

    enum Problem: String, LocalizedError {
        case outside = "起点需要在视频范围内"
        case waiting = "请先完成或取消上一个标记"
        case end = "终点需要晚于起点，且不超过片尾"
        var errorDescription: String? { rawValue }
    }

    mutating func save(_ point: ClipMarker) throws {
        guard point.time.isFinite, point.time >= 0, (point.time * 1000).rounded() < (duration * 1000).rounded() else { throw Problem.outside }
        if let end = point.end {
            guard end.isFinite, end <= duration, end > point.time,
                  (end * 1000).rounded() > (point.time * 1000).rounded() else { throw Problem.end }
        } else if let pending, pending.id != point.id { throw Problem.waiting }
        points.removeAll { $0.id == point.id }
        let index = points.firstIndex { $0.time > point.time } ?? points.endIndex
        points.insert(point, at: index)
    }

    /// Two clicks make one independent clip. Rejected out points leave its start intact.
    @discardableResult
    mutating func mark(at seconds: Double, color: MarkerColor) throws -> ClipMarker {
        var point: ClipMarker
        if let start = pending {
            point = start
            point.end = seconds
        } else {
            point = ClipMarker(time: seconds, color: color)
        }
        try save(point)
        return point
    }

    mutating func remove(_ id: UUID) { points.removeAll { $0.id == id } }
}

/// Store deliberate edits separately from automatically collected playback history.
/// Private playback never loads, changes or persists a regular file's markers.
final class MarkerStore {
    private let defaults: UserDefaults
    private var temporary: [URL: [ClipMarker]] = [:]
    private(set) var file: URL?
    private(set) var isTemporary = false
    private(set) var timeline = MarkerTimeline(duration: 0)

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func key(_ file: URL) -> String {
        let digest = SHA256.hash(data: Data(file.standardizedFileURL.path.utf8))
        return "markers.v1." + Data(digest).base64EncodedString()
    }

    func load(_ url: URL?, duration: Double, temporary isPrivate: Bool) {
        if !isPrivate { temporary.removeAll() }
        isTemporary = isPrivate
        file = url?.standardizedFileURL
        var points: [ClipMarker] = []
        if let file {
            if isPrivate {
                points = temporary[file] ?? []
            } else if let data = defaults.data(forKey: key(file)) {
                points = (try? PropertyListDecoder().decode([ClipMarker].self, from: data)) ?? []
            }
        }
        timeline = MarkerTimeline(duration: duration, points: points)
    }

    func update(_ edit: (inout MarkerTimeline) throws -> Void) throws {
        guard let file else { throw MarkerTimeline.Problem.outside }
        var copy = timeline
        try edit(&copy)
        if isTemporary {
            temporary[file] = copy.points
        } else if copy.points.isEmpty {
            defaults.removeObject(forKey: key(file))
        } else {
            defaults.set(try PropertyListEncoder().encode(copy.points), forKey: key(file))
        }
        timeline = copy
    }
}
