import Foundation

/// Edit only the 36-byte display matrix of each video track in a staged copy.
/// Track dimensions, sample offsets, encoded packets and other tracks stay intact.
enum MovieRotationMatrix {
    private enum Failure: LocalizedError {
        case malformed, unsupported, noVideo, verification

        var errorDescription: String? {
            switch self {
            case .malformed: return "视频容器结构不完整，无法安全写入方向。"
            case .unsupported: return "此视频的画面变换或容器格式不支持无损旋转。"
            case .noVideo: return "没有找到可旋转的视频轨道。"
            case .verification: return "视频方向写入后校验失败。"
            }
        }
    }

    static func apply(clockwiseDegrees: Int, to copy: URL) throws {
        guard clockwiseDegrees.isMultiple(of: 90) else { throw Failure.unsupported }
        let turns = (clockwiseDegrees % 360 + 360) % 360 / 90
        guard turns != 0 else { return }
        let file = try FileHandle(forUpdating: copy)
        defer { try? file.close() }
        let reader = Reader(file: file)
        let root = try reader.boxes(in: 0..<file.seekToEnd(), keeping: ["moov", "mdat"])
        guard root.contains(where: { $0.type == "mdat" && !$0.bytes.isEmpty }) else { throw Failure.malformed }
        let movie = try reader.boxes(in: single("moov", root), keeping: ["trak", "mvhd", "cmov"])
        guard !movie.contains(where: { $0.type == "cmov" }) else { throw Failure.unsupported }
        // A nonidentity movie-level transform would be composed after the track transforms.
        let header = try single("mvhd", movie)
        let base = try reader.matrixOffset(header, versionZeroOffset: 36)
        guard base + 64 <= header.upperBound else { throw Failure.malformed }
        guard try reader.words(at: base, count: 9, within: header) == [one, 0, 0, 0, one, 0, 0, 0, unity]
        else { throw Failure.unsupported }

        // Validate every track before modifying any of them, including secondary video angles.
        var patches: [(UInt64, Data)] = []
        for track in movie where track.type == "trak" {
            let children = try reader.boxes(in: track.bytes, keeping: ["tkhd", "mdia"])
            let media = try reader.boxes(in: single("mdia", children), keeping: ["hdlr"])
            let handler = try single("hdlr", media)
            guard handler.lowerBound + 24 <= handler.upperBound else { throw Failure.malformed }
            let kind = try reader.read(handler.lowerBound + 8, count: 4, within: handler)
            guard kind == Data("vide".utf8) else { continue }
            let tkhd = try single("tkhd", children)
            let offset = try reader.matrixOffset(tkhd, versionZeroOffset: 40)
            let fields = try reader.words(at: offset, count: 11, within: tkhd)
            patches.append((offset, try rotated(fields, turns: turns)))
        }
        guard !patches.isEmpty else { throw Failure.noVideo }
        for (offset, bytes) in patches {
            try file.seek(toOffset: offset)
            try file.write(contentsOf: bytes)
            try file.seek(toOffset: offset)
            guard try file.read(upToCount: bytes.count) == bytes else { throw Failure.verification }
        }
        try file.synchronize()
    }

    private static let one: Int64 = 1 << 16
    private static let unity: Int64 = 1 << 30

    private static func rotated(_ fields: [Int64], turns: Int) throws -> Data {
        // QuickTime uses row vectors [x y 1] and a downward-positive y axis.
        // [a b 0; c d 0; tx ty 1] is signed 16.16 except the final column (2.30).
        var a = fields[0], b = fields[1], c = fields[3], d = fields[4]
        let width = fields[9], height = fields[10]
        guard fields[2] == 0, fields[5] == 0, fields[8] == unity, width > 0, height > 0,
              (abs(a) == one && abs(d) == one && b == 0 && c == 0) ||
              (abs(b) == one && abs(c) == one && a == 0 && d == 0)
        else { throw Failure.unsupported }

        // Phone cameras usually translate the transformed rectangle to (0,0).
        // FFmpeg also emits pure rotations without that translation. Accept both,
        // but do not reinterpret a deliberately offset multi-layer composition.
        func origin(_ x: Int64, _ y: Int64) -> Int64 {
            (x < 0 ? width : 0) + (y < 0 ? height : 0)
        }
        guard (fields[6] == 0 && fields[7] == 0) ||
              (fields[6] == origin(a, c) && fields[7] == origin(b, d)) else { throw Failure.unsupported }
        for _ in 0..<turns { (a, b, c, d) = (-b, a, -d, c) }
        let values = [a, b, 0, c, d, 0, origin(a, c), origin(b, d), unity]
        var result = Data()
        for value in values {
            guard var word = Int32(exactly: value)?.bigEndian else { throw Failure.unsupported }
            withUnsafeBytes(of: &word) { result.append(contentsOf: $0) }
        }
        return result
    }

    private struct Box {
        let type: String
        let bytes: Range<UInt64>
    }

    private static func single(_ type: String, _ boxes: [Box]) throws -> Range<UInt64> {
        let matches = boxes.filter { $0.type == type }
        guard matches.count == 1 else { throw Failure.malformed }
        return matches[0].bytes
    }

    private struct Reader {
        let file: FileHandle

        func read(_ offset: UInt64, count: Int, within parent: Range<UInt64>) throws -> Data {
            guard parent.contains(offset), UInt64(count) <= parent.upperBound - offset else { throw Failure.malformed }
            try file.seek(toOffset: offset)
            guard let data = try file.read(upToCount: count), data.count == count else { throw Failure.malformed }
            return data
        }

        func words(at offset: UInt64, count: Int, within parent: Range<UInt64>) throws -> [Int64] {
            let data = try read(offset, count: count * 4, within: parent)
            return data.withUnsafeBytes { raw in
                (0..<count).map { i in
                    Int64(Int32(bigEndian: raw.loadUnaligned(fromByteOffset: i * 4, as: Int32.self)))
                }
            }
        }

        func matrixOffset(_ header: Range<UInt64>, versionZeroOffset: UInt64) throws -> UInt64 {
            let version = try read(header.lowerBound, count: 1, within: header)[0]
            guard version <= 1 else { throw Failure.unsupported }
            // Version 1 widens creation/modification times and duration by four bytes each.
            return header.lowerBound + versionZeroOffset + (version == 1 ? 12 : 0)
        }

        func boxes(in parent: Range<UInt64>, keeping types: Set<String>) throws -> [Box] {
            var cursor = parent.lowerBound, result: [Box] = []
            var remaining = types
            while cursor < parent.upperBound {
                let header = try read(cursor, count: 8, within: parent)
                let type = String(decoding: header.suffix(4), as: UTF8.self)
                var size = UInt64(header.withUnsafeBytes { UInt32(bigEndian: $0.loadUnaligned(as: UInt32.self)) })
                var prefix: UInt64 = 8
                if size == 1 {
                    let extended = try read(cursor + 8, count: 8, within: parent)
                    size = extended.withUnsafeBytes { UInt64(bigEndian: $0.loadUnaligned(as: UInt64.self)) }
                    prefix = 16
                } else if size == 0 {
                    size = parent.upperBound - cursor
                }
                guard size >= prefix, size <= parent.upperBound - cursor else { throw Failure.malformed }
                if remaining.contains(type) {
                    // A fragmented movie can have thousands of media-data boxes.
                    // We only need proof that a nonempty one exists.
                    if type == "mdat", size > prefix { remaining.remove(type) }
                    guard result.count < 4096 else { throw Failure.unsupported }
                    result.append(Box(type: type, bytes: (cursor + prefix)..<(cursor + size)))
                }
                cursor += size
            }
            return result
        }
    }
}
