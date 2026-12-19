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
            ui.refreshPreviewCaptions()
        }
        func cue(_ seconds: Double, lines: Int) {
            player.seek(to: seconds)
            wait("Unexpected text at \(seconds) seconds") {
                let text = engine.getString("sub-text") ?? ""
                return abs(engine.getDouble("time-pos") - seconds) < 0.03 &&
                    engine.getString("seeking") == "no" && text.split(separator: "\n").count == lines
            }
            ui.refreshPreviewCaptions()
        }
        func hover(_ width: CGFloat) {
            ui.hover(0.5, duration: player.duration, file: media, width: width)
            ui.layoutSubtreeIfNeeded()
        }
        func gap() -> CGFloat {
            let frame = ui.preview.frame
            precondition(!ui.preview.isHidden && !frame.isEmpty && ui.videoBounds.contains(frame))
            precondition(!ui.tabBar.isHidden && frame.maxY <= ui.tabBar.frame.minY)
            precondition(frame.minY >= ui.controls.frame.maxY + 6)
            return frame.minY - ui.controls.frame.maxY
        }

        resize(1647, 926)
        cue(5, lines: 0)
        hover(200)
        precondition(gap() == 6)
        // Keep the pointer still. The player's current cue drives clearance.
        cue(2, lines: 1)
        let single = gap()
        precondition(single > 6)
        cue(5, lines: 0)
        precondition(gap() == 6)
        cue(8, lines: 2)
        let double = gap()
        precondition(double > single)
        player.toggleSubtitles()
        ui.refreshPreviewCaptions()
        precondition(gap() == 6)
        player.toggleSubtitles()
        ui.refreshPreviewCaptions()
        precondition(gap() == double)

        resize(480, 270)
        _ = gap()
        hover(0)
        precondition(gap() >= 6 && ui.preview.frame.height == 26)
        cue(5, lines: 0)
        precondition(gap() == 6)
        player.toggleInfo()
        hover(340)
        precondition(gap() >= 6 && !ui.info.isHidden)
        if ui.info.frame.intersects(ui.preview.frame) { precondition(ui.info.alphaValue == 0) }
        ui.hover(nil, duration: player.duration)
        precondition(ui.preview.isHidden && ui.info.alphaValue == 1 && ui.toast.alphaValue == 1)
        player.toggleInfo()

        // Two simultaneous ASS dialogue events, then a sign above one line
        // of dialogue. Neither case should reserve a fixed two-line gap.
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
        let dual = gap()
        precondition((98...128).contains(dual))
        hover(200)
        cue(8, lines: 2)
        precondition(gap() > 6 && gap() < dual)
        cue(5, lines: 0)
        precondition(gap() == 6)

        // A visible secondary subtitle need not share the primary position.
        cue(2, lines: 2)
        precondition(engine.setString("secondary-sid", value: srtID))
        precondition(engine.setString("sub-visibility", value: "no"))
        precondition(engine.setString("secondary-sub-pos", value: "0"))
        wait("Missing secondary cue") { engine.getString("secondary-sub-text") == "Single line" }
        ui.refreshPreviewCaptions()
        precondition(gap() == 6)
        precondition(engine.setString("secondary-sub-pos", value: "85"))
        ui.refreshPreviewCaptions()
        precondition(gap() > 6)
        precondition(engine.setString("secondary-sid", value: "no"))
        precondition(engine.setString("sub-visibility", value: "yes"))
        ui.hover(nil, duration: player.duration)
        print("Preview layout passed: SRT and ASS cues, subtitle visibility, resize, time tip and HUD recovery")
    }
}
