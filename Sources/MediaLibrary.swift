import Foundation

/// Playlist and local playback history. Directory scans are independent
/// of the playlist, so callers can run them off the UI thread.
final class MediaLibrary {
    static let videoExtensions: Set<String> = [
        "3g2", "3gp", "asf", "avi", "divx", "dv", "f4v", "flv", "h264", "h265",
        "hevc", "m2t", "m2ts", "m2v", "m4v", "mkv", "mov", "mp4", "mpeg", "mpg",
        "mts", "mxf", "ogv", "qt", "rm", "rmvb", "ts", "vob", "webm", "wmv"
    ]
    static let audioExtensions: Set<String> = [
        "aac", "ac3", "aif", "aiff", "alac", "amr", "ape", "caf", "dff", "dsf",
        "dts", "eac3", "flac", "m4a", "m4b", "mka", "mp2", "mp3", "oga", "ogg",
        "opus", "tak", "tta", "wav", "weba", "wma", "wv"
    ]
    private static let subtitleExtensions: Set<String> = [
        "ass", "idx", "lrc", "sami", "smi", "srt", "ssa", "sub", "sup", "ttml", "vtt"
    ]

    static func isVideo(_ url: URL) -> Bool {
        url.isFileURL && videoExtensions.contains(url.pathExtension.lowercased())
    }

    static func isMedia(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return url.isFileURL && (videoExtensions.contains(ext) || audioExtensions.contains(ext))
    }

    static func isSubtitle(_ url: URL) -> Bool {
        url.isFileURL && subtitleExtensions.contains(url.pathExtension.lowercased())
    }

    private static let fileKeys: Set<URLResourceKey> = [
        .isRegularFileKey, .isDirectoryKey, .isHiddenKey, .isSymbolicLinkKey, .isPackageKey
    ]

    // Finder ordering handles 2 before 10, but collates 一、二、十 as text.
    // Normalize just explicit ordinals, leaving numerals in the title intact.
    private static let ordinal = try! NSRegularExpression(
        pattern: #"第\s*([零〇一二三四五六七八九十百千两兩0-9０-９]{1,8})\s*([集话話回期季])"#
    )
    private static func normalizedOrdinals(_ name: String) -> String {
        guard name.contains("第") else { return name }
        let value = NSMutableString(string: name)
        for match in ordinal.matches(in: name, range: NSRange(location: 0, length: value.length)).reversed() {
            var total = 0, digits = 0
            for character in value.substring(with: match.range(at: 1)) {
                guard let number = character.wholeNumberValue else { return name }
                if number < 10 {
                    digits = digits * 10 + number
                } else {
                    // 十、百、千 multiply the preceding digit. 十 alone means 10.
                    total += max(1, digits) * number
                    digits = 0
                }
            }
            let unit = value.substring(with: match.range(at: 2))
            value.replaceCharacters(in: match.range, with: "第\(total + digits)\(unit)")
        }
        return value as String
    }

    private static func sorted(_ files: [URL], by order: SortOrder = .name) -> [URL] {
        // Extract each key once. Folder scans can include thousands of files.
        let keys = files.map { file in
            let group: String
            switch order {
            case .directory: group = file.deletingLastPathComponent().path
            case .format: group = file.pathExtension.lowercased()
            default: group = ""
            }
            return (file: file, group: group, name: normalizedOrdinals(file.lastPathComponent))
        }
        return keys.sorted { a, b in
            if a.group != b.group {
                let groups = a.group.localizedStandardCompare(b.group)
                if groups != .orderedSame { return groups == .orderedAscending }
            }
            let names = a.name.localizedStandardCompare(b.name)
            return names == (order == .reverseName ? .orderedDescending : .orderedAscending)
        }.map(\.file)
    }

    private static func children(of directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(fileKeys), options: .skipsHiddenFiles
        )
    }

    /// Preserve drop order, walking each folder in Finder order. Never descend
    /// into bundles or follow symbolic links found inside a dropped directory.
    static func expand(_ urls: [URL]) -> [URL] {
        var result: [URL] = []
        var visited = Set<URL>()
        func visit(_ url: URL) {
            guard url.isFileURL, let values = try? url.resourceValues(forKeys: fileKeys),
                  values.isHidden != true, values.isSymbolicLink != true else { return }
            let file = url.standardizedFileURL
            guard visited.insert(file).inserted else { return }
            if values.isDirectory == true {
                if values.isPackage != true, let entries = try? children(of: file) {
                    sorted(entries).forEach(visit)
                }
            } else if values.isRegularFile == true && isMedia(file) {
                result.append(file)
            }
        }
        urls.forEach(visit)
        return result
    }

    private static func mediaFiles(in directory: URL, extensions: Set<String>) throws -> [URL] {
        let entries = try children(of: directory)
        return sorted(entries.compactMap { file in
            guard extensions.contains(file.pathExtension.lowercased()),
                  let values = try? file.resourceValues(forKeys: fileKeys),
                  values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
            return file.standardizedFileURL
        })
    }

    /// Manual queue additions always use video types, even from an audio row.
    static func videos(in directory: URL) throws -> [URL] {
        try mediaFiles(in: directory, extensions: videoExtensions)
    }

    /// Automatic episode and song discovery stays within the same media kind.
    static func siblings(of url: URL) -> [URL] {
        guard isMedia(url) else { return [] }
        let extensions = isVideo(url) ? videoExtensions : audioExtensions
        return (try? mediaFiles(in: url.deletingLastPathComponent(), extensions: extensions)) ?? []
    }

    /// Use an explicit episode marker first, then accept short numbers at a
    /// word boundary. This avoids treating a resolution or year as an episode.
    private static let episodePatterns = [
        #"^(.*?)s\s*([0-9]{1,2})\s*e(?:p)?\s*[0-9]{1,4}(?![0-9])"#,
        #"^(.*?)第[0-9]+[集话話回期]"#,
        #"^(.*?)(?:^|\s)(?:episode|ep|e)\s*[0-9]{1,4}(?![0-9a-z])"#,
        #"^(.*?)\[\s*[0-9]{1,3}\s*\]"#,
        #"^()[0-9]{1,3}$"#,
        #"^(.+?)\s[0-9]{1,3}(?:\s(?:[0-9]{3,4}p|4k|8k))?$"#,
        #"^([^0-9]+?)[0-9]{1,3}$"#
    ].map { try! NSRegularExpression(pattern: $0) }

    private enum EpisodeKey: Equatable {
        case series(String, season: Int?)
        case leadingNumber(pattern: Int, season: Int?, title: String)
    }

    private static func episodeKey(_ url: URL) -> EpisodeKey? {
        let stem = normalizedOrdinals(url.deletingPathExtension().lastPathComponent
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: #"[\s._–—-]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces))
        let name = stem as NSString
        for (index, pattern) in episodePatterns.enumerated() {
            guard let match = pattern.firstMatch(in: stem, range: NSRange(location: 0, length: name.length)) else { continue }
            let title = name.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let season = index == 0 ? Int(name.substring(with: match.range(at: 2))) : nil
            if !title.isEmpty { return .series(title, season: season) }
            // A leading marker alone gives no series identity. Keep the text
            // that follows it so "[01] 电影甲" won't match "[02] 电影乙".
            let suffix = name.substring(from: NSMaxRange(match.range)).trimmingCharacters(in: .whitespaces)
            return .leadingNumber(pattern: index, season: season, title: suffix)
        }
        return nil
    }

    static func similarSiblings(of url: URL) -> [URL] {
        guard isMedia(url) else { return [] }
        guard let key = episodeKey(url) else { return [url] }
        let matches = siblings(of: url).filter { episodeKey($0) == key }
        return matches.contains(url.standardizedFileURL) ? matches : [url]
    }

    private(set) var items: [URL] = []
    private(set) var currentIndex: Int?
    var current: URL? { currentIndex.map { items[$0] } }

    private func assign(_ urls: [URL], selecting selected: URL?, selectFirst: Bool = true) {
        items.removeAll()
        addUnique(urls)
        currentIndex = selected.flatMap { items.firstIndex(of: $0.standardizedFileURL) }
        if currentIndex == nil && selectFirst { currentIndex = items.indices.first }
    }

    private func addUnique(_ urls: [URL]) {
        var seen = Set(items)
        for url in urls where Self.isMedia(url) {
            let file = url.standardizedFileURL
            if seen.insert(file).inserted { items.append(file) }
        }
    }

    func replace(_ urls: [URL], selecting selected: URL? = nil) {
        prepareReplacement()
        assign(urls, selecting: selected)
        savePlaylist()
    }

    func append(_ urls: [URL], selectFirst: Bool = true) {
        let previousCount = items.count
        addUnique(urls)
        if items.count != previousCount {
            if previousCount == 0 {
                prepareReplacement()
                if selectFirst { currentIndex = items.indices.first }
            }
            // Adding items keeps the same player, so no new load event follows.
            if previousCount > 0 { awaitingNewFile = false }
            savePlaylist()
        }
    }

    func select(_ index: Int) {
        guard items.indices.contains(index), index != currentIndex else { return }
        currentIndex = index
        savePlaylist()
    }

    func deselect() {
        currentIndex = nil
        savePlaylist()
    }

    func remove(_ index: Int) {
        guard items.indices.contains(index) else { return }
        items.remove(at: index)
        removedLastItem = items.isEmpty
        if let selected = currentIndex {
            if index < selected {
                currentIndex = selected - 1
            } else if index == selected {
                currentIndex = items.indices.contains(index) ? index : items.indices.last
            }
        }
        savePlaylist()
    }

    /// Destination is the item's index in the final playlist.
    func move(from: Int, to: Int) {
        guard items.indices.contains(from), items.indices.contains(to), from != to else { return }
        let selected = current
        let moved = items.remove(at: from)
        items.insert(moved, at: to)
        currentIndex = selected.flatMap { items.firstIndex(of: $0) }
        savePlaylist()
    }

    /// Use model indices for all actions, including clicks in filtered results.
    func indices(matching query: String) -> [Int] {
        let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return Array(items.indices) }
        return items.indices.filter { index in
            let name = items[index].lastPathComponent
            return words.allSatisfy { name.localizedStandardContains($0) }
        }
    }

    /// The table supplies an insertion boundary. move(from:to:) takes final row indices.
    static func dropTarget(from row: Int, before boundary: Int,
                           visible: [Int]) -> (from: Int, to: Int)? {
        guard visible.indices.contains(row), (0...visible.count).contains(boundary) else { return nil }
        let to = boundary > row ? boundary - 1 : boundary
        guard row != to else { return nil }
        return (visible[row], visible[to])
    }

    enum SortOrder: Int, CaseIterable {
        case name, reverseName, directory, format
    }

    func sort(_ order: SortOrder) {
        guard items.count > 1 else { return }
        let selected = current
        items = Self.sorted(items, by: order)
        currentIndex = selected.flatMap { items.firstIndex(of: $0) }
        savePlaylist()
    }

    func adjacent(_ offset: Int, wrap: Bool = false) -> Int? {
        guard let index = currentIndex else { return nil }
        if wrap {
            return (index + offset % items.count + items.count) % items.count
        }
        guard offset >= -index, offset < items.count - index else { return nil }
        return index + offset
    }

    private let defaults: UserDefaults
    private let recentKey = "media.recent"
    private let positionKey = "media.positions"
    private let queueKey = "media.queue.v1"
    private let playedKey = "media.played.v1"
    private let collectionsKey = "media.namedQueues.v1"
    private let historyLimit = 30
    private var cleared = false
    private var awaitingNewFile = false
    private var removedLastItem = false
    private(set) var containsPrivateItems = false
    var isPrivateSession = false {
        didSet {
            if isPrivateSession { containsPrivateItems = true }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var historyEnabled: Bool {
        !isPrivateSession && (defaults.object(forKey: "remember") as? Bool ?? true)
    }
    private var canRemember: Bool {
        historyEnabled && !cleared && !containsPrivateItems
    }
    var persistsQueue: Bool {
        canRemember && (defaults.object(forKey: "playlist.persist") as? Bool ?? true)
    }

    /// Only a deliberate new open lifts the clear barrier. Timer callbacks,
    /// pending file-loaded events, automatic advances and shutdown cannot do so.
    func beginManualOpen() {
        // Replacing the queue saves the outgoing player's position before
        // the next file loads. Never reintroduce that cleared position.
        if cleared { awaitingNewFile = true }
        cleared = false
    }

    // Turning private mode off does not publish the current queue. A fresh
    // non-private replacement may be saved, but never the outgoing position.
    private func prepareReplacement() {
        if containsPrivateItems && !isPrivateSession { awaitingNewFile = true }
        containsPrivateItems = isPrivateSession
    }

    private struct Snapshot: Codable {
        var paths: [String]
        var selected: String?

        var urls: [URL] {
            paths.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0, isDirectory: false) }
        }
    }

    private func snapshot() -> Data? {
        guard !items.isEmpty else { return nil }
        let queue = Snapshot(paths: items.map(\.path), selected: current?.path)
        return try? PropertyListEncoder().encode(queue)
    }

    // A disabled launch can leave a saved queue unread. Turning saving back
    // on should only erase that snapshot if the user actually emptied a list.
    func syncPlaylistPreference() {
        guard !items.isEmpty || removedLastItem else { return }
        savePlaylist()
    }

    func savePlaylist() {
        guard persistsQueue else { return }
        removedLastItem = false
        if items.isEmpty {
            defaults.removeObject(forKey: queueKey)
            return
        }
        if let data = snapshot() { defaults.set(data, forKey: queueKey) }
    }

    @discardableResult
    func restorePlaylist() -> Bool {
        guard persistsQueue, let data = defaults.data(forKey: queueKey) else { return false }
        return restore(data)
    }

    private func restore(_ data: Data) -> Bool {
        guard let queue = try? PropertyListDecoder().decode(Snapshot.self, from: data) else { return false }
        // Don't enumerate folders or drop temporarily disconnected media.
        let urls = queue.urls
        guard urls.contains(where: Self.isMedia) else { return false }
        let selected = queue.selected.map { URL(fileURLWithPath: $0, isDirectory: false) }
        prepareReplacement()
        assign(urls, selecting: selected, selectFirst: selected != nil)
        return !items.isEmpty
    }

    // A named list is an explicit copy, independent of automatic history.
    private var collections: [String: Data] {
        defaults.dictionary(forKey: collectionsKey) as? [String: Data] ?? [:]
    }

    var playlistNames: [String] {
        collections.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    @discardableResult
    func savePlaylist(named name: String, overwrite: Bool = false, allowPrivate: Bool = false) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !containsPrivateItems || allowPrivate, let data = snapshot() else { return false }
        var saved = collections
        guard saved[name] == nil || overwrite else { return false }
        saved[name] = data
        defaults.set(saved, forKey: collectionsKey)
        return true
    }

    @discardableResult
    func openPlaylist(named name: String) -> Bool {
        guard let data = collections[name], restore(data) else { return false }
        beginManualOpen()
        savePlaylist()
        return true
    }

    @discardableResult
    func renamePlaylist(_ oldName: String, to newName: String) -> Bool {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        var saved = collections
        guard !name.isEmpty, saved[name] == nil, let data = saved.removeValue(forKey: oldName) else { return false }
        saved[name] = data
        defaults.set(saved, forKey: collectionsKey)
        return true
    }

    func deletePlaylist(named name: String) {
        var saved = collections
        saved.removeValue(forKey: name)
        defaults.set(saved, forKey: collectionsKey)
    }

    var showsPlayed: Bool { defaults.object(forKey: "playlist.showPlayed") as? Bool ?? true }
    var canMarkPlayed: Bool { canRemember && showsPlayed }
    var playedPaths: Set<String> {
        guard canMarkPlayed else { return [] }
        return Set(defaults.stringArray(forKey: playedKey) ?? [])
    }

    func markPlayed(_ url: URL, played: Bool = true) {
        guard canMarkPlayed, Self.isMedia(url) else { return }
        guard !awaitingNewFile || items.contains(url.standardizedFileURL) else { return }
        let path = url.standardizedFileURL.path
        var paths = playedPaths
        if played {
            guard paths.insert(path).inserted else { return }
        } else {
            guard paths.remove(path) != nil else { return }
        }
        defaults.set(Array(paths), forKey: playedKey)
    }

    private var recentPaths: [String] { defaults.stringArray(forKey: recentKey) ?? [] }
    private var positions: [String: Double] {
        defaults.dictionary(forKey: positionKey) as? [String: Double] ?? [:]
    }

    var recent: [URL] {
        guard historyEnabled && !cleared else { return [] }
        return recentPaths.map { URL(fileURLWithPath: $0, isDirectory: false) }
    }

    func removeFromRecent(_ url: URL) {
        guard canRemember else { return }
        let path = url.standardizedFileURL.path
        let paths = recentPaths
        if paths.contains(path) { defaults.set(paths.filter { $0 != path }, forKey: recentKey) }
    }

    func remember(_ url: URL) {
        guard canRemember, Self.isMedia(url) else { return }
        // A late event from the discarded private player must not lift the
        // barrier protecting its final progress update.
        guard !awaitingNewFile || current == url.standardizedFileURL else { return }
        awaitingNewFile = false
        let path = url.standardizedFileURL.path
        var paths = recentPaths
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        defaults.set(Array(paths.prefix(historyLimit)), forKey: recentKey)
    }

    func savePosition(_ time: Double, duration: Double, for url: URL) {
        guard canRemember, !awaitingNewFile, Self.isMedia(url),
              time.isFinite, duration.isFinite, duration > 0 else { return }
        let path = url.standardizedFileURL.path
        let resumable = time > 0 && duration - time > min(0.25, duration * 0.05)
        var saved = positions
        let next = resumable ? time : nil
        guard saved[path] != next else { return }
        saved[path] = next
        if saved.count > historyLimit {
            // Keep offsets for the whole queue, even when a season is longer
            // than the recent-files menu. No filesystem calls are required.
            let keep = Set(recentPaths).union(items.map(\.path)).union([path])
            saved = saved.filter { keep.contains($0.key) }
        }
        defaults.set(saved, forKey: positionKey)
    }

    func resumePosition(for url: URL) -> Double? {
        guard canRemember, Self.isMedia(url) else { return nil }
        return positions[url.standardizedFileURL.path]
    }

    func clearHistory(clearQueue: Bool = false) {
        cleared = true
        removedLastItem = false
        if clearQueue {
            items.removeAll()
            currentIndex = nil
            containsPrivateItems = isPrivateSession
        }
        for key in [queueKey, recentKey, positionKey, playedKey] {
            defaults.removeObject(forKey: key)
        }
    }
}
