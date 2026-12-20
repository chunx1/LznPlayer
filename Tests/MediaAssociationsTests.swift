import Foundation
import UniformTypeIdentifiers

/// No Launch Services writes or consent dialogs. Every lookup and change uses a fake handler.
@main @MainActor struct MediaAssociationsTests {
    static func main() async {
        let app = URL(fileURLWithPath: "/mock/LznPlayer.app")
        let other = URL(fileURLWithPath: "/mock/Other.app")
        let types: [String: UTType] = [
            "mov": .quickTimeMovie, "qt": .quickTimeMovie, "mp4": .mpeg4Movie,
            "avi": .avi, "mpg": .mpeg, "mpeg": .mpeg, "mp3": .mp3,
            "aif": .aiff, "aiff": .aiff, "ts": UTType("com.microsoft.typescript") ?? .sourceCode,
            "mkv": .data, "webm": .movie, "wav": .audio
        ]
        let video = MediaFormat.list(.video) { types[$0] }
        let audio = MediaFormat.list(.audio) { types[$0] }
        let videoExtensions = video.flatMap(\.extensions)
        let audioExtensions = audio.flatMap(\.extensions)
        precondition(Set(videoExtensions) == MediaLibrary.videoExtensions)
        precondition(Set(audioExtensions) == MediaLibrary.audioExtensions)
        precondition(Set(videoExtensions).isDisjoint(with: audioExtensions))
        precondition(Set(video.compactMap(\.type)) == [.mpeg4Movie, .quickTimeMovie, .avi, .mpeg])
        precondition(Set(audio.compactMap(\.type)) == [.aiff, .mp3])
        precondition(video.filter { $0.type == .quickTimeMovie }.count == 1)
        precondition(audio.first { $0.type == .aiff }?.extensions == ["aif", "aiff"])

        let mp4 = video.first { $0.type == .mpeg4Movie }!
        let mov = video.first { $0.type == .quickTimeMovie }!
        let avi = video.first { $0.type == .avi }!
        let mpeg = video.first { $0.type == .mpeg }!
        let ts = video.first { $0.extensions.contains("ts") }!
        precondition(mov.extensions == ["mov", "qt"] && ts.type == nil)

        var owners: [UTType: URL] = [.mpeg4Movie: app, .quickTimeMovie: other, .mp3: other]
        var writes: [UTType] = []
        var progress: [String] = []
        let service = MediaAssociations(app: app, lookup: { owners[$0] }, change: { target, type in
            precondition(target == app)
            writes.append(type)
            if type == .avi { throw CocoaError(.fileWriteNoPermission) }
            owners[type] = target
        })
        precondition(service.read(mp4).isDefault && !service.read(mp4).available)
        precondition(!service.read(ts).available && service.read(avi).available)
        precondition(service.read(mov).name == "Other")
        let result = await service.apply([ts, mp4, mov, avi, avi, mpeg]) { progress.append($0.id) }
        precondition(!result.stopped && Set(result.failures.keys) == [avi.id])
        precondition(writes == [.quickTimeMovie, .avi, .mpeg])
        precondition(progress == [mov.id, avi.id, mpeg.id])
        precondition(service.read(mov).isDefault && service.read(mpeg).isDefault)
        precondition(owners[.mp3] == other && owners[.avi] == nil)

        // A successful completion alone does not prove Finder actually changed the handler.
        var reads: [UTType: Int] = [:]
        let delayed = MediaAssociations(app: app, lookup: { type in
            reads[type, default: 0] += 1
            return type == .avi && reads[type] == 3 ? app : other
        }, change: { _, _ in })
        let checked = await delayed.apply([mov, avi]) { _ in }
        precondition(!checked.stopped && Set(checked.failures.keys) == [mov.id])
        precondition(reads[.quickTimeMovie] == 3 && reads[.avi] == 3)

        let cancellations: [Error] = [CancellationError(), CocoaError(.userCancelled),
                                     NSError(domain: NSOSStatusErrorDomain, code: -128)]
        for cancellation in cancellations {
            writes.removeAll()
            let cancel = MediaAssociations(app: app, lookup: { _ in other }, change: { _, type in
                writes.append(type)
                throw cancellation
            })
            let stopped = await cancel.apply([avi, mov]) { _ in }
            precondition(stopped.stopped && stopped.failures.isEmpty && writes == [.avi])
        }
        print("Media associations passed (mock handlers, aliases, conflicts, readback, failures and cancellation)")
    }
}
