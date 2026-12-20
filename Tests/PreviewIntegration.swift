import AppKit

extension DropIntegration {
    @MainActor static func checkPreviewLayout(_ player: PlayerController, _ media: URL) {
        let ui = player.ui, engine = player.engine
        let srt = media.deletingLastPathComponent().appendingPathComponent("Preview-\(UUID()).srt")
        try! """
        1
        00:00:01,000 --> 00:00:03,000
        Single line

        2
        00:00:06,000 --> 00:00:10,000
        First line
        Second line

        """.write(to: srt, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: srt) }
        if !ui.sidebar.isHidden { player.togglePlaylist() }
        player.open([media, srt])
        wait("Preview fixture or its subtitle did not load") {
            player.loaded && player.active == media && engine.getDouble("sid") > 0
        }
        player.pause(true)
        let original = ui.frame.size
        defer { player.stop(); ui.setFrameSize(original) }

        func resize(_ width: CGFloat, _ height: CGFloat) {
            ui.setFrameSize(NSSize(width: width, height: height))
            ui.showTabs(true)
            ui.layoutSubtreeIfNeeded()
            player.placeSubtitles()
        }
        func cue(_ seconds: Double, lines: Int) {
            player.seek(to: seconds)
            wait("Unexpected text at \(seconds) seconds") {
                let text = engine.getString("sub-text") ?? ""
                return abs(engine.getDouble("time-pos") - seconds) < 0.03 &&
                    engine.getString("seeking") == "no" && text.split(separator: "\n").count == lines
            }
        }
        func hover(_ width: CGFloat) {
            ui.hover(0.5, duration: player.duration, file: media, width: width)
            ui.layoutSubtreeIfNeeded()
        }
        func anchoredFrame() -> CGRect {
            ui.layoutSubtreeIfNeeded()
            let frame = ui.preview.frame
            precondition(!ui.preview.isHidden && !frame.isEmpty && ui.videoBounds.contains(frame))
            precondition(!ui.tabBar.isHidden && frame.maxY <= ui.tabBar.frame.minY)
            precondition(frame.minY == ui.controls.frame.maxY + 6)
            return frame
        }

        resize(1647, 926)
        cue(5, lines: 0)
        hover(200)
        let plain = anchoredFrame()
        precondition(plain.width == 200 && plain.height == 136)
        precondition(ui.subviews.firstIndex(of: ui.preview)! > ui.subviews.firstIndex(of: engine)!)
        // The preview should cover, rather than move around, rendered cues.
        // Re-hover to exercise the layout even if the pointer has not moved.
        for (second, lines) in [(2.0, 1), (5.0, 0), (8.0, 2)] {
            cue(second, lines: lines)
            hover(200)
            precondition(anchoredFrame() == plain)
        }
        player.toggleSubtitles()
        precondition(anchoredFrame() == plain)
        player.toggleSubtitles()
        precondition(anchoredFrame() == plain)

        resize(480, 270)
        precondition(anchoredFrame().height > 26)
        hover(0)
        let tip = anchoredFrame()
        precondition(tip.height == 26)
        ui.audioOnly = true
        hover(200)
        precondition(anchoredFrame() == tip)
        ui.audioOnly = false
        hover(0)
        cue(5, lines: 0)
        precondition(anchoredFrame() == tip)
        hover(340)
        let beforeHUD = anchoredFrame()
        player.toggleInfo()
        precondition(anchoredFrame() == beforeHUD && !ui.info.isHidden)
        precondition(ui.info.frame.intersects(beforeHUD) && ui.info.alphaValue == 0)
        ui.show("测试提示")
        precondition(anchoredFrame() == beforeHUD && ui.toast.alphaValue == 0)
        ui.hover(nil, duration: player.duration)
        precondition(ui.preview.isHidden && ui.info.alphaValue == 1 && ui.toast.alphaValue == 1)
        player.toggleInfo()

        // Test simultaneous and split ASS dialogue, then a secondary track.
        let ass = srt.deletingPathExtension().appendingPathExtension("ass")
        try! """
        [Script Info]
        ScriptType: v4.00+
        PlayResX: 1280
        PlayResY: 720
        [V4+ Styles]
        Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
        Style: Default,Arial,48,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,10,10,32,1
        Style: Small,Arial,40,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,10,10,1,1
        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:03.50,Default,,0,0,0,,这是一行用于检查预览位置的中文字幕
        Dialogue: 0,0:00:01.00,0:00:03.50,Small,,0,0,0,,これはプレビューの位置を確認するための字幕です
        Dialogue: 0,0:00:06.00,0:00:10.00,Default,,0,0,0,,{\\an8}Top
        Dialogue: 0,0:00:06.00,0:00:10.00,Small,,0,0,0,,Bottom

        """.write(to: ass, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: ass) }
        let srtID = engine.getString("sid")!
        player.open([ass])
        wait("ASS track did not load") { engine.getString("current-tracks/sub/codec") == "ass" }
        resize(1647, 926)
        cue(2, lines: 2)
        ui.hover(0.12, duration: player.duration, file: media, width: 200)
        let side = anchoredFrame()
        precondition(side.size == plain.size && side.midX < plain.midX)
        hover(200)
        precondition(anchoredFrame() == plain)
        cue(8, lines: 2)
        hover(200)
        precondition(anchoredFrame() == plain)
        cue(5, lines: 0)
        precondition(anchoredFrame() == plain)

        // A visible secondary subtitle need not share the primary position.
        cue(2, lines: 2)
        precondition(engine.setString("secondary-sid", value: srtID))
        precondition(engine.setString("sub-visibility", value: "no"))
        precondition(engine.setString("secondary-sub-pos", value: "0"))
        wait("Missing secondary cue") { engine.getString("secondary-sub-text") == "Single line" }
        hover(200)
        precondition(anchoredFrame() == plain)
        precondition(engine.setString("secondary-sub-pos", value: "85"))
        hover(200)
        precondition(anchoredFrame() == plain)
        precondition(engine.setString("secondary-sid", value: "no"))
        precondition(engine.setString("sub-visibility", value: "yes"))
        ui.hover(nil, duration: player.duration)
        print("Preview anchored above slider: SRT, ASS, secondary cues, visibility, resize, time tip and HUD recovery")
    }
}
