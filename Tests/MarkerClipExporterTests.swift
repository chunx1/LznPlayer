import Foundation

/// Inputs are synthetic fixtures from Tests/MarkerClipExporter.sh.
@main
struct MarkerClipExporterTests {
    struct Unexpected: Error { let label: String }

    @MainActor static func main() async throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let destination = dir.appendingPathComponent("标记", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        for name in ["片 源.mp4", "片 源.mkv", "片 源.webm", "无声.mkv"] {
            let from = dir.appendingPathComponent(name)
            let to = destination.appendingPathComponent(name + ".mp4")
            var updates: [Double] = []
            try await MarkerClipExporter.export(source: from, start: 2.4, end: 4.6, to: to) { value in
                precondition(value.isFinite && (0...1).contains(value))
                updates.append(value)
            }
            precondition(updates.first == 0 && updates.last == 1)
            precondition(FileManager.default.fileExists(atPath: to.path))
        }

        let source = dir.appendingPathComponent("片 源.mp4")
        let output = destination.appendingPathComponent("empty.mp4")
        for (input, start, end) in [(source, 1.0, 0.0), (source, -1.0, 2.0), (source, 0.0, .nan),
                                   (source, 12.0, 18.0), (dir.appendingPathComponent("坏片.mkv"), 0.0, 2.0),
                                   (dir.appendingPathComponent("片 源.mkv"), 0.0, 0.012),
                                   (dir.appendingPathComponent("无画面.mp4"), 1.0, 2.0)] {
            do {
                try await MarkerClipExporter.export(source: input, start: start, end: end, to: output)
                throw Unexpected(label: "Invalid clip succeeded: \(input.lastPathComponent) \(start)–\(end)")
            } catch let failure as Unexpected { throw failure }
            catch { precondition(!FileManager.default.fileExists(atPath: output.path)) }
        }

        // Cancel after the private output folder is created, before publishing.
        let cancelled = Task {
            try await MarkerClipExporter.export(source: dir.appendingPathComponent("片 源.mkv"),
                                                start: 1, end: 4, to: output) { fraction in
                if fraction == 0 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do {
            try await cancelled.value
            throw Unexpected(label: "Cancellation did not throw")
        } catch is CancellationError {}
        let names = try FileManager.default.contentsOfDirectory(atPath: destination.path)
        precondition(names.count == 4 && names.allSatisfy { $0.hasSuffix(".mp4") })

        let original = Data("do not overwrite".utf8)
        try original.write(to: output, options: .withoutOverwriting)
        do {
            try await MarkerClipExporter.export(source: source, start: 1, end: 3, to: output)
            throw Unexpected(label: "Attempted overwrite succeeded")
        } catch let failure as Unexpected { throw failure }
        catch {
            let after = try Data(contentsOf: output)
            precondition(after == original)
        }
        try FileManager.default.removeItem(at: output)
        print("Marker clip exporter passed error, cancellation, cleanup and overwrite checks")
    }
}
