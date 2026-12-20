import AVFoundation

/// Render a point-in-time selection independently of the active player. The caller
/// owns the final name and Finder tags. No shell, user mpv configuration or external
/// encoders are involved.
enum MarkerClipExporter {
    typealias ProgressHandler = @MainActor (Double) -> Void

    private enum Failure: LocalizedError {
        case invalidRange, unavailable, exists, encoding, incomplete, tooShort, noVideo, missingAudio, stalled

        var errorDescription: String? {
            switch self {
            case .invalidRange: return "请检查片段的开始和结束时间。"
            case .unavailable: return "无法读取这部本地视频，请检查原文件和访问权限。"
            case .exists: return "同名文件已存在，未覆盖原文件。"
            case .encoding: return "无法将此片段编码为 MP4，请检查视频格式和可用磁盘空间。"
            case .incomplete: return "片段未完整导出，请检查时间范围和原视频。"
            case .tooShort: return "片段不足一帧，请延长标记范围。"
            case .noVideo: return "没有可导出的视频轨道。"
            case .missingAudio: return "片段缺少原视频的音轨，已停止导出。"
            case .stalled: return "导出长时间没有进展，已停止。"
            }
        }
    }

    static func export(source: URL, start: Double, end: Double, to destination: URL,
                       progress: @escaping ProgressHandler = { _ in }) async throws {
        try Task.checkCancellation()
        guard start.isFinite, end.isFinite, start >= 0, end > start,
              end < Double(Int64.max) / 60_000 else { throw Failure.invalidRange }
        let files = FileManager.default
        guard source.isFileURL, destination.isFileURL, files.isReadableFile(atPath: source.path),
              (try? source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { throw Failure.unavailable }
        guard !files.fileExists(atPath: destination.path) else { throw Failure.exists }

        // Encoders may create an empty/partial output before failing. Work on
        // the same volume and publish only a closed, validated movie.
        let work = destination.deletingLastPathComponent()
            .appendingPathComponent(".lzn-clip-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: work, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: work) }
        let movie = work.appendingPathComponent("clip.mp4")
        await progress(0)
        do {
            try await render(source, start, end, movie, progress)
            try Task.checkCancellation()
            try files.moveItem(at: movie, to: destination)
        } catch {
            try Task.checkCancellation()
            throw error
        }
        await progress(1)
    }

    private static func render(_ source: URL, _ start: Double, _ end: Double, _ movie: URL,
                               _ progress: @escaping ProgressHandler) async throws {
        let span = end - start
        if ["mp4", "m4v", "mov", "qt", "3gp", "3g2", "dv", "mxf"].contains(source.pathExtension.lowercased()) {
            let asset = localAsset(source)
            if (try? await asset.load(.hasProtectedContent)) == true { throw Failure.unavailable }
            // AVFoundation may wait indefinitely on a range wholly beyond EOF.
            var stop = end
            if let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0 {
                guard start < length, end <= length + 0.1 else { throw Failure.invalidRange }
                stop = min(end, length)
            }
            do {
                let audio = try await native(asset, start, stop, movie, progress)
                try await validate(movie, span, audio)
                return
            } catch {
                try Task.checkCancellation()
                // A supported container may contain unsupported codecs.
                if FileManager.default.fileExists(atPath: movie.path) {
                    try FileManager.default.removeItem(at: movie)
                }
            }
        }
        let audio = try await encode(source, start, end, movie, progress)
        // mpv finishes the MP4 trailer when its private instance is destroyed.
        try await validate(movie, span, audio)
    }

    private static func localAsset(_ url: URL) -> AVURLAsset {
        AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue,
            AVURLAssetPreferPreciseDurationAndTimingKey: true
        ])
    }

    private static func native(_ asset: AVURLAsset, _ start: Double, _ end: Double, _ movie: URL,
                               _ progress: @escaping ProgressHandler) async throws -> Bool {
        try Task.checkCancellation()
        guard try await asset.load(.isExportable),
              try await asset.loadTracks(withMediaType: .video).count == 1,
              let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality),
              session.supportedFileTypes.contains(.mp4) else { throw Failure.encoding }
        let audio = try await !asset.loadTracks(withMediaType: .audio).isEmpty
        session.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 60_000),
                                        end: CMTime(seconds: end, preferredTimescale: 60_000))
        // A bare timeRange export may leave a hidden preceding GOP in the file.
        // Render the source track's actual orientation and frame timing instead.
        session.videoComposition = try await AVVideoComposition.videoComposition(withPropertiesOf: asset)
        session.metadata = []
        try Task.checkCancellation()
        if #available(macOS 15.0, *) {
            let states = session.states(updateInterval: 0.12)
            let observation = Task { @MainActor in
                for await state in states {
                    guard !Task.isCancelled else { break }
                    if case let .exporting(value) = state {
                        progress(min(0.99, value.fractionCompleted))
                    }
                }
            }
            defer { observation.cancel() }
            try await session.export(to: movie, as: .mp4)
        } else {
            try await session.export(to: movie, as: .mp4)
        }
        return audio
    }

    private static func encode(_ source: URL, _ start: Double, _ end: Double, _ movie: URL,
                               _ progress: ProgressHandler) async throws -> Bool {
        try Task.checkCancellation()
        guard let player = mpv_create() else { throw Failure.encoding }
        defer { mpv_terminate_destroy(player) }
        let options = [
            ("config", "no"), ("load-scripts", "no"), ("ytdl", "no"),
            ("autoload-files", "no"), ("access-references", "no"), ("sub", "no"), ("audio-display", "no"),
            ("input-media-keys", "no"), ("input-default-bindings", "no"),
            ("osc", "no"), ("osd-level", "0"), ("save-position-on-quit", "no"),
            ("demuxer", "lavf"), ("demuxer-lavf-o", "protocol_whitelist=file"),
            ("cache-on-disk", "no"), ("hwdec", "no"), ("ocopy-metadata", "no"),
            // Hold until the selected tracks are known, even on very short clips.
            ("pause", "yes"), ("hr-seek", "yes"),
            ("start", String(format: "%.9f", start)), ("end", String(format: "%.9f", end)),
            ("o", movie.path), ("of", "mp4"), ("ovc", "h264_videotoolbox"),
            ("ovcopts", "allow_sw=1,b=28000000"), ("oac", "aac"), ("oacopts", "b=192000")
        ]
        for (name, value) in options {
            guard mpv_set_option_string(player, name, value) >= 0 else { throw Failure.encoding }
        }
        for name in ["load-stats-overlay", "load-osd-console", "load-auto-profiles"] {
            mpv_set_option_string(player, name, "no")
        }
        guard mpv_initialize(player) >= 0 else { throw Failure.encoding }
        let result = "loadfile".withCString { command in
            source.path.withCString { path in
                var argv: [UnsafePointer<CChar>?] = [command, path, nil]
                return mpv_command(player, &argv)
            }
        }
        guard result >= 0 else { throw Failure.unavailable }

        func selected(_ name: String) -> Bool {
            guard let raw = mpv_get_property_string(player, name) else { return false }
            defer { mpv_free(raw) }
            return (Int(String(cString: raw)) ?? 0) > 0
        }
        var audio: Bool?
        var previous = start
        let clock = ContinuousClock()
        var lastChange = clock.now
        while true {
            try Task.checkCancellation()
            while let event = mpv_wait_event(player, 0)?.pointee, event.event_id != MPV_EVENT_NONE {
                switch event.event_id {
                case MPV_EVENT_FILE_LOADED:
                    guard selected("vid") else { throw Failure.noVideo }
                    var length = 0.0
                    if mpv_get_property(player, "duration", MPV_FORMAT_DOUBLE, &length) >= 0,
                       length.isFinite, length > 0, start >= length || end > length + 0.1 {
                        throw Failure.invalidRange
                    }
                    // An empty video interval can leave the muxer waiting for
                    // the first video packet while audio is already available.
                    var rate = 0.0
                    if mpv_get_property(player, "container-fps", MPV_FORMAT_DOUBLE, &rate) >= 0,
                       rate.isFinite, rate > 0, (end - start) * rate < 0.999 {
                        throw Failure.tooShort
                    }
                    audio = selected("aid")
                    guard mpv_set_property_string(player, "pause", "no") >= 0 else { throw Failure.encoding }
                case MPV_EVENT_END_FILE:
                    guard let endFile = event.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee,
                          endFile.reason == MPV_END_FILE_REASON_EOF, endFile.error >= 0,
                          let audio else { throw Failure.encoding }
                    return audio
                default: break
                }
            }
            var position = 0.0
            if mpv_get_property(player, "time-pos", MPV_FORMAT_DOUBLE, &position) >= 0,
               position.isFinite, position > previous {
                previous = position
                lastChange = clock.now
                await progress(min(0.99, (position - start) / (end - start)))
            }
            guard lastChange.duration(to: clock.now) < .seconds(120) else { throw Failure.stalled }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private static func validate(_ movie: URL, _ expected: Double, _ audio: Bool) async throws {
        try Task.checkCancellation()
        let asset = localAsset(movie)
        guard try await asset.load(.isPlayable),
              let video = try await asset.loadTracks(withMediaType: .video).first
        else { throw Failure.noVideo }
        let duration = try await asset.load(.duration).seconds
        let range = try await video.load(.timeRange)
        let rate = try await video.load(.nominalFrameRate)
        // Rounding to a real video frame and an AAC packet is expected at the cut.
        let tolerance = max(0.075, min(0.5, 1.5 / Double(max(rate, 1))))
        guard duration > 0, range.duration.seconds > 0,
              abs(duration - expected) < tolerance,
              abs(range.duration.seconds - expected) < tolerance else { throw Failure.incomplete }
        if audio {
            guard let sound = try await asset.loadTracks(withMediaType: .audio).first,
                  try await sound.load(.timeRange).duration.seconds > 0 else { throw Failure.missingAudio }
        }
    }
}
