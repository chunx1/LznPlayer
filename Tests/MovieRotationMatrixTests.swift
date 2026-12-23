import AVFoundation

@main
struct MovieRotationMatrixTests {
    static func main() async throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        func file(_ name: String) -> URL { directory.appendingPathComponent(name) }
        func rotate(_ name: String, by degrees: Int) throws -> URL {
            let copy = file("out-" + name)
            try FileManager.default.copyItem(at: file(name), to: copy)
            try MovieRotationMatrix.apply(clockwiseDegrees: degrees, to: copy)
            return copy
        }
        let movie = try rotate("color.mp4", by: 90)
        let tracks = try await AVURLAsset(url: movie).loadTracks(withMediaType: .video)
        let transform = try await tracks[0].load(.preferredTransform)
        precondition(transform == CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 96, ty: 0))

        let original = try Data(contentsOf: file("color.mp4"))
        let after = try Data(contentsOf: movie)
        let tkhd = original.range(of: Data("tkhd".utf8))!.upperBound
        let matrix = (tkhd + 40)..<(tkhd + 76)
        precondition(original.count == after.count && original[matrix] != after[matrix])
        precondition(original[..<matrix.lowerBound] == after[..<matrix.lowerBound])
        precondition(original[matrix.upperBound...] == after[matrix.upperBound...])

        let fullTurn = file("full.mp4")
        try after.write(to: fullTurn)
        for _ in 0..<3 { try MovieRotationMatrix.apply(clockwiseDegrees: 90, to: fullTurn) }
        let restored = try Data(contentsOf: fullTurn)
        precondition(restored == original)
        _ = try rotate("dual.m4v", by: 270)
        _ = try rotate("existing.mov", by: 90)
        _ = try rotate("short.3gp", by: 180)

        // Exercise v1 timestamps and large-size boxes without allocating gigabytes.
        let sample = file("fixture.mp4")
        func word(_ n: Int32) -> Data { withUnsafeBytes(of: n.bigEndian) { Data($0) } }
        func box(_ type: String, _ payload: Data) -> Data {
            word(1) + Data(type.utf8) + word(0) + word(Int32(payload.count + 16)) + payload
        }
        let unit: Int32 = 65536
        let identity = [unit, 0, 0, 0, unit, 0, 0, 0, 1 << 30].reduce(Data()) { $0 + word($1) }
        let header = box("mvhd", word(1 << 24) + Data(count: 44) + identity + Data(count: 28))
        let video = box("mdia", box("hdlr", Data(count: 8) + Data("vide".utf8) + Data(count: 12)))
        func track(_ matrix: Data) -> Data {
            let prefix = word(1 << 24) + Data(count: 48)
            let size = word(160 * unit) + word(96 * unit)
            return box("trak", box("tkhd", prefix + matrix + size) + video)
        }
        let payload = word(0) + Data("mdat".utf8) + Data(count: 32)
        let valid = box("moov", header + track(identity)) + payload
        try valid.write(to: sample)
        try MovieRotationMatrix.apply(clockwiseDegrees: 90, to: sample)
        let edited = try Data(contentsOf: sample)
        precondition(edited == box("moov", header + track(Data(after[matrix]))) + payload)

        // Invalid input must not even partially modify the first track.
        var tilted = identity
        tilted[0] = 1
        let badTrack = box("moov", header + track(identity) + track(tilted)) + payload
        for broken in [badTrack, Data(valid.dropFirst(2)), Data(valid.prefix(64)), Data(),
                       box("moov", header) + payload, word(1) + Data("moov".utf8) + Data(repeating: 255, count: 8)] {
            try broken.write(to: sample)
            do {
                try MovieRotationMatrix.apply(clockwiseDegrees: 90, to: sample)
                preconditionFailure("Invalid matrix or atom accepted")
            } catch {
                let unchanged = try Data(contentsOf: sample)
                precondition(unchanged == broken)
            }
        }
        print("Movie rotation matrix, AVFoundation, v1 timestamps and malformed inputs passed")
    }
}
