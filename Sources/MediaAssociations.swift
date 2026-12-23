import AppKit
import UniformTypeIdentifiers

/// Finder assigns handlers to content types. For example, MOV and QT typically
/// share one type. Never request a parent type such as public.movie or public.data.
struct MediaFormat {
    enum Kind: Int, CaseIterable {
        case video, audio
        var title: String { self == .video ? "视频" : "音频" }
        var extensions: Set<String> { self == .video ? MediaLibrary.videoExtensions : MediaLibrary.audioExtensions }
    }

    let extensions: [String]
    let type: UTType?
    var title: String { extensions.map { $0.uppercased() }.joined(separator: " / ") }
    var id: String { type?.identifier ?? title }

    static func list(_ kind: Kind, resolve: (String) -> UTType? = { UTType(filenameExtension: $0) }) -> [MediaFormat] {
        let preferred = kind == .video ? ["mp4", "mkv", "mov", "avi", "webm", "m4v", "wmv"]
                                      : ["mp3", "m4a", "flac", "wav", "aac", "ogg"]
        let order = preferred + kind.extensions.subtracting(preferred).sorted()
        let other = kind == .video ? MediaLibrary.audioExtensions : MediaLibrary.videoExtensions
        var groups: [MediaFormat] = []
        for ext in order where kind.extensions.contains(ext) {
            guard let type = resolve(ext),
                  let tags = type.tags[.filenameExtension], tags.contains(ext), other.isDisjoint(with: tags),
                  matches(type, ext: ext, kind: kind) else {
                groups.append(MediaFormat(extensions: [ext], type: nil))
                continue
            }
            if let i = groups.firstIndex(where: { $0.type == type }) {
                groups[i] = MediaFormat(extensions: groups[i].extensions + [ext], type: type)
            } else {
                groups.append(MediaFormat(extensions: [ext], type: type))
            }
        }
        return groups
    }

    private static func matches(_ type: UTType, ext: String, kind: Kind) -> Bool {
        if type.isDynamic { return type.tags[.filenameExtension] == [ext] }
        switch kind {
        case .video:
            // .ts may instead be source code, depending on the installed software.
            return type.conforms(to: .movie) || type.conforms(to: .video) ||
                (ext == "asf" && type.identifier == "com.microsoft.advanced-systems-format")
        case .audio: return type.conforms(to: .audio)
        }
    }
}

@MainActor
final class MediaAssociations {
    struct Status {
        let format: MediaFormat
        let owner: URL?
        let isDefault: Bool
        var available: Bool { format.type != nil && !isDefault }
        var name: String {
            guard format.type != nil else { return "系统类型不明确" }
            return owner?.deletingPathExtension().lastPathComponent ?? "未指定"
        }
    }

    typealias Lookup = (UTType) -> URL?
    typealias Change = (URL, UTType) async throws -> Void
    private let lookup: Lookup
    private let change: Change
    private let app: URL
    private let identifier: String?

    init(app: URL = Bundle.main.bundleURL, lookup: @escaping Lookup = { NSWorkspace.shared.urlForApplication(toOpen: $0) },
         change: @escaping Change = { url, type in
            // The SDK also exposes an overload with a nil completion handler.
            // Always wait for the actual result, including any system consent UI.
            try await withCheckedThrowingContinuation { (result: CheckedContinuation<Void, Error>) in
                NSWorkspace.shared.setDefaultApplication(at: url, toOpen: type) { error in
                    if let error { result.resume(throwing: error) }
                    else { result.resume() }
                }
            }
         }) {
        self.app = app
        identifier = Bundle(url: app)?.bundleIdentifier
        self.lookup = lookup
        self.change = change
    }

    func read(_ format: MediaFormat) -> Status {
        let owner = format.type.flatMap(lookup)
        let ours = owner.map { url in
            url.standardizedFileURL == app.standardizedFileURL ||
                (identifier != nil && Bundle(url: url)?.bundleIdentifier == identifier)
        } ?? false
        return Status(format: format, owner: owner, isDefault: ours)
    }

    struct Result {
        var failures: [String: String] = [:]
        var stopped = false
    }

    /// One request at a time. Already associated, unselected and unrecognized
    /// types are never written. Cancellation stops the rest of the batch.
    func apply(_ formats: [MediaFormat], progress: (MediaFormat) -> Void) async -> Result {
        var result = Result()
        var seen = Set<String>()
        for format in formats {
            if Task.isCancelled { result.stopped = true; break }
            guard let type = format.type, seen.insert(format.id).inserted, read(format).available else { continue }
            progress(format)
            var failure = "macOS 未更改默认应用"
            do {
                try Task.checkCancellation()
                try await change(app, type)
            } catch {
                let ns = error as NSError
                if error is CancellationError
                    || (ns.domain == NSCocoaErrorDomain && ns.code == NSUserCancelledError)
                    || (ns.domain == NSOSStatusErrorDomain && ns.code == Int(userCanceledErr)) {
                    result.stopped = true
                    break
                }
                failure = error.localizedDescription
            }
            // A pending system request can finish after Stop, even on the last format.
            if Task.isCancelled { result.stopped = true; break }
            // Finder's handler can update after the callback, even if it reported an error.
            if read(format).isDefault { continue }
            do {
                try await Task.sleep(nanoseconds: 200_000_000)
            } catch {
                result.stopped = true
                break
            }
            if !read(format).isDefault { result.failures[format.id] = failure }
        }
        return result
    }
}
