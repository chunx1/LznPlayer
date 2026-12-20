import Foundation

enum MarkerOutput {
    static func folder(for source: URL) -> URL {
        source.deletingLastPathComponent().appendingPathComponent("标记", isDirectory: true)
    }

    /// Don't follow a pre-existing symlink or silently choose a different destination.
    static func prepareDefault(for source: URL) throws -> URL {
        let directory = folder(for: source)
        let manager = FileManager.default
        if !manager.fileExists(atPath: directory.path) {
            try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        }
        let info = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isWritableKey])
        guard info.isDirectory == true, info.isSymbolicLink != true, info.isWritable == true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        return directory
    }

    private static func safe(_ name: String, allowance: Int) -> String {
        let invalid = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:"))
        let trimmed = name.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        var result = ""
        for char in trimmed {
            if result.utf8.count + String(char).utf8.count > allowance { break }
            result.append(char)
        }
        return result
    }

    private static func name(source: URL, point: ClipMarker, end: Double) -> String {
        let base = safe(source.deletingPathExtension().lastPathComponent, allowance: 86)
        let note = safe(point.title, allowance: 66)
        let range = [point.time, end].map {
            MarkerTime.text($0).replacingOccurrences(of: ":", with: "-")
        }.joined(separator: "_")
        return [base.isEmpty ? "片段" : base, range, note].filter { !$0.isEmpty }.joined(separator: "_")
    }

    struct Result {
        let file: URL
        let tagged: Bool
    }

    /// Render and tag first. Publish on the same volume with exclusive creation,
    /// including when an earlier batch has already exported this exact selection.
    static func write(_ point: ClipMarker, from source: URL, to directory: URL,
                      progress: @escaping MarkerClipExporter.ProgressHandler) async throws -> Result {
        guard let end = point.end, end > point.time, directory.isFileURL else { throw MarkerTimeline.Problem.end }
        try Task.checkCancellation()
        let name = name(source: source, point: point, end: end)
        let staging = directory.appendingPathComponent(".marker-\(UUID().uuidString).mp4", isDirectory: false)
        try await MarkerClipExporter.export(source: source, start: point.time, end: end, to: staging, progress: progress)
        defer { try? FileManager.default.removeItem(at: staging) }
        try Task.checkCancellation()
        // Volumes without Finder metadata still get the requested video. Tell
        // the user explicitly when the color cannot be kept on that volume.
        let tagged = (try? point.color.apply(to: staging)) != nil
        var suffix = 1
        while true {
            try Task.checkCancellation()
            let stem = suffix == 1 ? name : "\(name) (\(suffix))"
            let output = directory.appendingPathComponent(stem + ".mp4", isDirectory: false)
            if renamex_np(staging.path, output.path, UInt32(RENAME_EXCL)) == 0 {
                return Result(file: output, tagged: tagged)
            }
            let error = errno
            guard error == EEXIST else {
                // Some non-APFS volumes do not implement exclusive rename.
                if error == ENOTSUP || error == EINVAL {
                    do {
                        try FileManager.default.moveItem(at: staging, to: output)
                        return Result(file: output, tagged: tagged)
                    } catch CocoaError.fileWriteFileExists { suffix += 1; continue }
                }
                throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO)
            }
            suffix += 1
        }
    }
}
